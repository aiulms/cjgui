// Publish the accepted scene to the overlay, preserving attached input and focus.

- (void)setNodesFromProjection:(NSArray<CJGuiInternalComposableSceneNode *> *)nodes {
    self.activeTextDirtyVisibleRectValid = NO;
    BOOL permitsLocalReplacement = YES;
#ifdef CJGUI_INTERNAL_TESTING
    permitsLocalReplacement = !self.testForceFullProjectionReplacementOnce;
    self.testForceFullProjectionReplacementOnce = NO;
#endif
#ifdef CJGUI_INTERNAL_TESTING
    // Honest attribution for the active refresh this projection triggers: a
    // geometry/clip change or an external value replacement names the reason
    // instead of letting the work fall into Unknown.
    BOOL projectionExternalContentChanged = NO;
    BOOL projectionGeometryChanged = NO;
#endif
    CJGuiInternalComposableSceneNode *previousActive = nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.node.resourceId == self.activeNodeResourceId &&
            node.node.nodeKind == self.activeNodeKind) {
            previousActive = node; break;
        }
    }
    BOOL previousFocusWasCurrent = previousActive && previousActive.index == self.activeNodeIndex &&
        previousActive.node.projectionVersion == self.activeProjectionVersion;
    NSArray<CJGuiInternalComposableSceneNode *> *nextNodes = [nodes copy] ?: @[];
    self.nodes = nextNodes;
    for(CJGuiInternalComposableSceneNode *n in nextNodes)CjguiTraceSingleLinePlacement(self.session,n,1);
    // AppKit needs the concrete type list up front, while Cangjie owns which
    // stable node may accept it. Replacing this list at the same committed
    // scene boundary prevents a retired target from accepting a later drop.
    [self unregisterDraggedTypes];
    NSMutableArray<NSPasteboardType> *dragTypes = [NSMutableArray array];
    for (CJGuiInternalComposableDataTransferItem *item in self.session.composableDataTransferItems) {
        if (item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET) continue;
        NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
        if (type && ![dragTypes containsObject:type]) [dragTypes addObject:type];
        if ([item.format isEqualToString:kCjguiLocalImageBatchFormat]) {
            for (NSPasteboardType imageType in @[NSPasteboardTypeFileURL, NSPasteboardTypePNG,
                                                @"public.jpeg", NSPasteboardTypeTIFF]) {
                if (![dragTypes containsObject:imageType]) [dragTypes addObject:imageType];
            }
        }
        if (item.item.localPngFileAllowed && [item.format isEqualToString:@"image/png"] &&
            ![dragTypes containsObject:NSPasteboardTypeFileURL]) [dragTypes addObject:NSPasteboardTypeFileURL];
    }
    if (dragTypes.count == 0) [dragTypes addObject:NSPasteboardTypeString];
    [self registerForDraggedTypes:dragTypes];
    if (CjguiDataTransferTraceEnabled()) {
        NSRect frame = self.window ? self.window.frame : NSZeroRect;
        NSLog(@"cjgui: transfer target registration window=%ld frame=%.1f,%.1f,%.1f,%.1f types=%@ scene=%llu",
              (long)(self.window ? self.window.windowNumber : 0), frame.origin.x, frame.origin.y, frame.size.width,
              frame.size.height, dragTypes, (unsigned long long)self.session.composableSceneVersion);
    }
    // A replacement projection may delete, disable or rebind the captured
    // target. Native then releases platform routing immediately; Cangjie
    // reconciles and emits the owner-visible cancel from its retained stable
    // capture record, so no raw native object crosses that boundary.
    BOOL acceptedContinuation = self.pointerCaptureContinuation &&
        self.pointerCaptureContinuation.offer.candidateSceneVersion == self.session.composableSceneVersion;
    if (self.pointerCaptureActive && (![self capturedPointerNode] || acceptedContinuation)) {
        CjguiNativePointerCaptureContinuation *continuation = self.pointerCaptureContinuation;
        BOOL mayPauseForAcceptedCandidate = continuation &&
            continuation.offer.candidateSceneVersion == self.session.composableSceneVersion;
        if (mayPauseForAcceptedCandidate) {
            continuation.acceptedSceneInstalled = YES;
            continuation.paused = YES;
            mayPauseForAcceptedCandidate = [self pointerContinuationMatchesAcceptedScene:continuation
                context:self.session];
        }
        if (!mayPauseForAcceptedCandidate) {
            self.pointerCaptureContinuation = nil;
            [self cancelPointerCapture];
        } else {
            // The actual new scene is accepted, but Cangjie has not yet
            // completed the owner/SourceMap proof. Do not route a pointer or
            // residence tick until complete revalidates the exact focus node.
            self.dragEdgeScrollGeneration += 1;
            self.dragEdgeScrollScheduled = NO;
            self.dragEdgeScrollDeadlineMicros = 0;
        }
    } else if (self.pointerCaptureContinuation) {
        // An offer for some other candidate cannot certify this publication.
        self.pointerCaptureContinuation = nil;
    }
    if (self.hoveredNodeId != 0 && ![self hoveredPressableNode]) {
        self.hoveredNodeId = 0; self.hoveredResourceId = -1; self.hoveredNodeKind = 0;
    }
    if (self.pressedNodeId != 0 && ![self pressedPressableNode]) {
        [self cancelPressAtPoint:NSMakePoint(self.pressedX, self.pressedY)];
        [self clearPressRouting];
    }
    if (self.dataTransferHoverNodeId != 0) {
        CJGuiInternalComposableSceneNode *hover = nil;
        for (CJGuiInternalComposableSceneNode *node in self.nodes) {
            if (node.node.nodeId == self.dataTransferHoverNodeId &&
                node.node.resourceId == self.dataTransferHoverResourceId &&
                node.node.nodeKind == self.dataTransferHoverNodeKind) {
                hover = node;
                break;
            }
        }
        if (!hover || ![self dataTransferItemForNode:hover role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET]) {
            [self clearDataTransferHoverAtPoint:NSZeroPoint];
        }
    }
    // Scroll offsets are local interaction state. A projection gap (object
    // switch, object page, window content replacement) must not discard the
    // reading viewport of the same document: the key names the stable
    // semantic/resource identity, so a later component that merely reuses a
    // node id cannot read it. Retain the value for that identity and bound
    // only the entries that are absent from the current projection.
    NSMutableSet<NSString *> *liveViewportKeys = [NSMutableSet set];
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            [liveViewportKeys addObject:[self multilineViewportKeyForNode:node]];
        }
    }
    NSMutableArray<NSString *> *absentViewportKeys = [NSMutableArray array];
    for (NSString *key in self.multilineScrollOffsets.allKeys) {
        if (![liveViewportKeys containsObject:key]) [absentViewportKeys addObject:key];
    }
    NSUInteger retainedAbsentLimit = 128;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
            node.multilineTextureScroll = [self multilineScrollOffsetForNode:node];
    }
    if (getenv("CJGUI_MULTILINE_KEY_TRACE"))
        fprintf(stderr, "CJGUI_ML_RETAIN nodeCount=%lu live=%lu absent=%lu total=%lu\n",
            (unsigned long)self.nodes.count, (unsigned long)liveViewportKeys.count,
            (unsigned long)absentViewportKeys.count, (unsigned long)self.multilineScrollOffsets.count);
    if (absentViewportKeys.count > retainedAbsentLimit) {
        for (NSUInteger index = 0; index < absentViewportKeys.count - retainedAbsentLimit; index++)
            [self.multilineScrollOffsets removeObjectForKey:absentViewportKeys[index]];
    }
    NSMutableSet<NSString *> *liveLayoutIdentities = [NSMutableSet set];
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            [liveLayoutIdentities addObject:[self multilineLayoutIdentityForNode:node]];
        }
    }
    for (NSString *key in [self.multilineLayoutCache.allKeys copy]) {
        BOOL hasLiveIdentity = NO;
        for (NSString *identity in liveLayoutIdentities) {
            if ([key hasPrefix:[NSString stringWithFormat:@"%@:", identity]]) {
                hasLiveIdentity = YES;
                break;
            }
        }
        if (!hasLiveIdentity) {
            [self.multilineLayoutCache removeObjectForKey:key];
            [self.multilineLayoutCacheOrder removeObject:key];
        }
    }
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t axStarted = CjguiMonotonicMicros();
#endif
    [self reconcileAccessibilityActions];
#ifdef CJGUI_INTERNAL_TESTING
    self.testProjectionAccessibilityMicros += CjguiMonotonicMicros() - axStarted;
#endif
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t inputStarted = CjguiMonotonicMicros();
#endif
    uint64_t ownerInputStarted = cjgui_internal_renderer_owner_trace_ns();
    // This check precedes every body synchronization. A new scene alone is
    // insufficient; a relocated mirror with different text stays unsettled.
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (!node.node.preservesActiveLocalText) [self settleActiveLocalEditForAcceptedNode:node];
    }
    CJGuiInternalQueuedInteraction *ownerEdit=self.session.activeCaretNavigation;
    BOOL caretEditPending=ownerEdit.caretEditApplied && ownerEdit.caretInputBranch.valid &&
        ownerEdit.caretInputBranch==self.session.caretInputBranch &&
        CjguiFrozenCaretSourceMatchesActual(self.session,ownerEdit.caretInputBranch.result);
    if (caretEditPending || (self.session.ownerSelectionHandoff.valid &&
        !self.session.ownerSelectionHandoff.completed) ||
        (CjguiResidentTextSourceMatchesActual(self.session,self.session.residentTextSource) &&
         CjguiResidentViewportInNodes(self.session.residentTextSource,self.nodes))) {
        // A SourceMap callback has applied this physical delete to its owner.
        // Its old actual adapter remains the captured A until the exact edited
        // version installs B; paint publication cannot replace this input basis.
        self.sourceInputParked=YES;
    } else if (CjguiSourceInstallPending(self.session)) {
        for (CJGuiInternalComposableSceneNode *node in self.nodes) {
            if (node.node.nodeId == self.session.ownedTextSessionNodeId &&
                node.node.resourceId == self.session.ownedTextSessionResourceId &&
                node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
                !node.node.preservesActiveLocalText &&
                (![node.value isEqualToString:self.inputProxy.string ?: @""] ||
                 ![(node.styleRunsSignature ?: @"") isEqualToString:self.activeTextRunsSignature ?: @""])) {
                // The candidate already owns a correctly prepared static
                // graph. Keep the old editable adapter intact and visibly
                // distinguish its source until this same restore request
                // installs the independently prepared actual adapter.
                self.sourceInputParked = YES;
                break;
            }
        }
    } else {
        self.sourceInputParked = NO;
    }
    NSWindow *window = self.window;
    NSResponder *responder = window.firstResponder;
    BOOL parkedHostStillResponds = self.sourceInputParked && window && window == NSApp.keyWindow &&
        window == self.session.window && self.session.composableSceneOverlay == self && self.inputHost &&
        responder == self.inputHost && CjguiSourceInstallPending(self.session) && !self.inputProxy.hasMarkedText;
    BOOL parkedHostRetainsFocus = parkedHostStillResponds && previousFocusWasCurrent &&
        previousActive.node.nodeId == self.activeNodeId && previousActive.node.resourceId == self.activeNodeResourceId &&
        previousActive.node.nodeKind == self.activeNodeKind;
    BOOL traceParkedFocus = parkedHostStillResponds && getenv("CJGUI_KEY_ENTRY_TRACE");
    BOOL focusRebased = NO;
    if (self.sourceInputParked && (responder == self || parkedHostRetainsFocus) && previousActive &&
        previousActive.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        !CjguiComposableNodeIsTextInput(previousActive.node.nodeKind)) {
        // During the source install either responder can represent the same
        // non-text control. Keep its accepted identity current for traversal;
        // this does not install the parked proxy or itself change focus.
        for (CJGuiInternalComposableSceneNode *node in self.nodes) {
            if (node.node.nodeId == previousActive.node.nodeId &&
                node.node.resourceId == previousActive.node.resourceId &&
                node.node.nodeKind == previousActive.node.nodeKind &&
                node.node.inputScope == previousActive.node.inputScope &&
                node.node.isInteractive != 0 && node.node.isReadOnly == 0 &&
                (node.semanticBindingKey == previousActive.semanticBindingKey ||
                 [node.semanticBindingKey isEqualToString:previousActive.semanticBindingKey])) {
                self.activeNodeIndex = node.index;
                self.activeProjectionVersion = node.node.projectionVersion;
                focusRebased = YES;
                break;
            }
        }
    }
    if (traceParkedFocus) {
        fprintf(stderr, "CJGUI_PENDING_SOURCE_TAB_REBASE applied=%d previous_current=%d "
            "node=%llu previous=%llu accepted=%llu binding=%llu\n",
            (int)focusRebased, (int)previousFocusWasCurrent, (unsigned long long)self.activeNodeId,
            (unsigned long long)(previousActive ? previousActive.node.projectionVersion : 0),
            (unsigned long long)self.session.composableSceneVersion,
            (unsigned long long)self.session.ownedTextSessionBindingEpoch);
    }
    CJGuiInternalComposableSceneNode *ordinaryMultiline = nil;
    if (self.activeNodeId != 0 && !self.sourceInputParked) {
        CJGuiInternalComposableSceneNode *replacement = nil;
        for (CJGuiInternalComposableSceneNode *node in self.nodes) {
            if (node.node.nodeId == self.activeNodeId && node.node.resourceId == self.activeNodeResourceId &&
                node.node.nodeKind == self.activeNodeKind) { replacement = node; break; }
        }
        // A disabled projection may retain its identity for layout purposes,
        // but it is no longer a valid TextKit target. Treat it as a focus
        // removal so pending marked text cannot later commit into a disabled
        // owner.
        if (replacement && replacement.node.isInteractive == 0) replacement = nil;
#ifdef CJGUI_INTERNAL_TESTING
        if (CjguiTestVerboseGlyphDiagnosticsEnabled()) {
            NSLog(@"cjgui: projection focus block activeNodeId=%llu replacement=%d kind=%u interactive=%d",
                  self.activeNodeId, replacement != nil,
                  replacement ? replacement.node.nodeKind : 0,
                  replacement ? replacement.node.isInteractive : 0);
        }
#endif
        if (replacement) {
            self.activeNodeIndex = replacement.index;
            self.activeProjectionVersion = replacement.node.projectionVersion;
            self.activeNodeResourceId = replacement.node.resourceId;
            self.activeNodeKind = replacement.node.nodeKind;
            if (replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
                (replacement.node.nodeId != self.session.ownedTextSessionNodeId ||
                 replacement.node.resourceId != self.session.ownedTextSessionResourceId)) {
                ordinaryMultiline = replacement;
            }
            if (replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
                self.inputProxy.editable = replacement.node.isReadOnly == 0;
                self.inputProxy.selectable = YES;
                if (replacement.node.isReadOnly != 0 && self.inputProxy.hasMarkedText)
                    [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
            }
            // A retained button, row, tab, or other non-text target owns no
            // TextKit state. Its projection may update accessibility and
            // focus identity, but it must not repurpose the shared text proxy
            // to hold that control's label or geometry.
            if (CjguiComposableNodeIsTextInput(replacement.node.nodeKind)) {
            // Resolve the "preserve the local text" transport hint BEFORE the proxy is
            // positioned. The hint travels as an in-band empty value (the window omits a
            // string it believes native already holds), so positioning first made the
            // proxy adopt "" and erase the edit the owner had just acknowledged; the
            // baseline recorded here was then read back from the emptied proxy, so
            // `hasLocalText` and `externalValueChanged` were computed from destroyed state.
            NSString *replacementValue = replacement.value ?: @"";
            BOOL preservesActiveLocalText = replacement.node.preservesActiveLocalText != 0 && previousActive &&
                previousActive.node.nodeId == replacement.node.nodeId &&
                previousActive.node.resourceId == replacement.node.resourceId &&
                previousActive.node.nodeKind == replacement.node.nodeKind &&
                replacement.node.nodeId == self.activeNodeId &&
                replacement.node.resourceId == self.activeNodeResourceId &&
                replacement.node.nodeKind == self.activeNodeKind &&
                CjguiComposableNodeIsTextInput(replacement.node.nodeKind);
            if (preservesActiveLocalText) {
                // Record the current proxy value as the new projection
                // baseline. The Cangjie owner already checked that its
                // accepted value matches this local event, so a later
                // external replacement still compares against this text.
                if(!replacement.preservedValueIsFrozen)
                    replacement.value = self.inputProxy.string ?: @"";
                replacementValue = replacement.value;
            }
            // The preserve hint is resolved only through the existing
            // owner-checked, same-active-identity transport path above.
            [self settleActiveLocalEditForAcceptedNode:replacement];
            [self positionInputProxyForNode:replacement];
            if (CjguiComposableNodeIsTextInput(replacement.node.nodeKind)) {
                self.inputProxy.editable = replacement.node.isReadOnly == 0;
                self.inputProxy.selectable = YES;
                // A RETAINED active text node keeps its Cangjie identity across a
                // scene commit, so the library-side focus restore correctly treats
                // it as unchanged and does not re-hand the native responder. If
                // the projection pass handed firstResponder back to the view (or
                // to another control), a keyboard event after the commit would
                // reach nothing even though the owner still declares this node
                // active. Re-install the SAME input proxy for the node the owner
                // already focused; this adds no new focus state and only runs
                // while this window is key.
                if (self.window.isKeyWindow && !CjguiInputProxyIsFirstResponder(self)) {
                    (void)[self activateInputHost];
                }
            }
            self.multilineScrollOffset = [self multilineScrollOffsetForNode:replacement];
            BOOL hasLocalText = previousActive && ![self.inputProxy.string isEqualToString:previousActive.value ?: @""];
            BOOL externalValueChanged = !preservesActiveLocalText && previousActive &&
                ![replacementValue isEqualToString:previousActive.value ?: @""];
#ifdef CJGUI_INTERNAL_TESTING
            projectionExternalContentChanged = externalValueChanged;
            if (previousActive && (previousActive.node.width != replacement.node.width ||
                previousActive.node.height != replacement.node.height ||
                previousActive.node.x != replacement.node.x || previousActive.node.y != replacement.node.y ||
                previousActive.node.clipWidth != replacement.node.clipWidth ||
                previousActive.node.clipHeight != replacement.node.clipHeight)) {
                projectionGeometryChanged = YES;
            }
#endif
            BOOL compositionMustCancel = self.inputProxy.hasMarkedText &&
                (externalValueChanged || replacement.node.isReadOnly != 0 || replacement.node.isInteractive == 0);
            BOOL reanchorInstalled = NO;
            if (compositionMustCancel) {
                fprintf(stderr, "CJGUI_REANCHOR_GATE external=%d armed=%d node=%llu/%lld/%u armedNode=%llu/%lld/%u "
                        "baseMatch=%d responder=%d owned=%d readOnly=%u interactive=%u\n",
                    (int)externalValueChanged, (int)self.armedReanchorActive,
                    (unsigned long long)replacement.node.nodeId, (long long)replacement.node.resourceId,
                    replacement.node.nodeKind,
                    (unsigned long long)self.armedReanchorNodeId, (long long)self.armedReanchorResourceId,
                    self.armedReanchorNodeKind,
                    (int)[self.armedReanchorBase isEqualToString:replacementValue],
                    (int)(CjguiInputProxyIsFirstResponder(self)),
                    (int)[self activeNodeOwnsCompositionSession],
                    replacement.node.isReadOnly, replacement.node.isInteractive);
            }
            if (compositionMustCancel && externalValueChanged && replacement.node.isReadOnly == 0 &&
                replacement.node.isInteractive != 0 && self.armedReanchorActive &&
                self.armedReanchorNodeId == replacement.node.nodeId &&
                self.armedReanchorResourceId == replacement.node.resourceId &&
                self.armedReanchorNodeKind == replacement.node.nodeKind &&
                [self.armedReanchorBase isEqualToString:replacementValue] &&
                CjguiInputProxyIsFirstResponder(self) &&
                self.activeNodeOwnsCompositionSession) {
                // REANCHOR: the owner projection advanced while this window's
                // arbitrated composition is live. Try to keep the platform
                // conversion on the new base instead of cancelling it; the
                // install reads back before it may claim success.
                uint32_t reanchorMechanism = 0;
                NSRange reanchorMarked = NSMakeRange(0, 0);
                NSRange reanchorInner = NSMakeRange(0, 0);
                CjguiInternalRendererStatus reanchorStatus = CjguiInstallCompositionReanchor(self,
                    (CJGuiInternalComposableInputProxy *)self.inputProxy, replacementValue,
                    self.armedReanchorStart16, self.armedReanchorLength16, &reanchorMechanism,
                    &reanchorMarked, &reanchorInner);
                self.armedReanchorBase = nil;
                self.armedReanchorActive = NO;
                self.armedReanchorNodeId = 0;
                self.armedReanchorResourceId = -1;
                self.armedReanchorNodeKind = 0;
                if (reanchorStatus == CJGUI_INTERNAL_RENDERER_OK) {
                    compositionMustCancel = NO;
                    reanchorInstalled = YES;
                    // The accepted baseline is the owner's new base; the proxy keeps the
                    // live preedit on top of it.
                    replacement.value = replacementValue;
                    self.activeTextLayoutSignature = nil;
                    self.activeTextBodyGeneration += 1;
                    self.activeTextVisibleParagraphEnd = 0;
                    if (replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                        self.activeTextFallbackHasPendingEdit = NO;
                        [self markActiveTextFallbackRunsDirtyForWholeValue];
                    }
                    self.activeTextLayoutNeedsVisibleGlyphs = YES;
                    self.activeTextHasExactContentHeight = NO;
                    self.activeTextKnownContentHeight = 0.0;
                    [self postAccessibilityValueChangedForNode:replacement];
                [self postAccessibilitySelectionChangedForNode:replacement];
            }
            }
            if (compositionMustCancel) {
                // Marked text belongs to the platform composition, not the
                // Cangjie domain. A newer value for this same identity is an
                // external replacement, so retaining the preedit would let
                // a later commit overwrite truth that the proxy no longer
                // represents. Cancel it under projection suppression, then
                // adopt the owner's value without enqueuing a human edit.
                self.applyingProjection = YES;
                [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
                self.inputProxy.string = replacementValue;
                NSUInteger start = MIN(self.inputProxy.selectedRange.location, self.inputProxy.string.length);
                NSUInteger end = MIN(NSMaxRange(self.inputProxy.selectedRange), self.inputProxy.string.length);
                self.inputProxy.selectedRange = NSMakeRange(start, end - start);
                self.applyingProjection = NO;
                self.activeTextLayoutSignature = nil;
                self.activeTextBodyGeneration += 1;
                self.activeTextVisibleParagraphEnd = 0;
                if (replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                    self.activeTextFallbackHasPendingEdit = NO;
                    [self markActiveTextFallbackRunsDirtyForWholeValue];
                }
                self.activeTextLayoutNeedsVisibleGlyphs = YES;
                self.activeTextHasExactContentHeight = NO;
                self.activeTextKnownContentHeight = 0.0;
                [self postAccessibilityValueChangedForNode:replacement];
                [self postAccessibilitySelectionChangedForNode:replacement];
            // A newer owner projection wins even when the proxy has an
            // unpumped local edit. That edit still carries the old rendered
            // version and will be rejected by Cangjie; retaining it here
            // would leave the platform adapter detached from authoritative
            // text until another edit happens.
            } else if (!reanchorInstalled && (externalValueChanged || !hasLocalText) &&
                       !self.inputProxy.hasMarkedText) {
#ifdef CJGUI_INTERNAL_TESTING
                if (CjguiTestVerboseGlyphDiagnosticsEnabled()) {
                    NSLog(@"cjgui: projection external branch prev=%d extChanged=%d hasLocal=%d marked=%d",
                          previousActive != nil, externalValueChanged, hasLocalText,
                          self.inputProxy.hasMarkedText);
                }
#endif
                BOOL textChanged = ![self.inputProxy.string isEqualToString:replacementValue];
                // A local modification keeps the unchanged span's attributes
                // and incremental layout: only a contiguous, cluster-aligned
                // minority span of the confirmed baseline is replaced. Same
                // identity is guaranteed by this branch; font style must not
                // have changed, or the whole body legitimately re-derives.
                BOOL styleCompatible = previousActive &&
                    previousActive.node.fontSize == replacement.node.fontSize &&
                    previousActive.node.fontWeight == replacement.node.fontWeight &&
                    previousActive.node.fontFamily == replacement.node.fontFamily;
                if (styleCompatible && replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                    NSString *attributes = [self activeTextAttributeSignatureForNode:replacement];
                    styleCompatible = [attributes isEqualToString:self.activeTextAttributeSignature];
                }
                NSRange removed = NSMakeRange(0, 0), inserted = NSMakeRange(0, 0);
                BOOL localApplied = NO;
                if (textChanged && styleCompatible && permitsLocalReplacement &&
                    CjguiExternalReplacementRange(self.inputProxy.string, replacementValue,
                                                  &removed, &inserted)) {
                    BOOL preservesVisibleBody = replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
                        self.activeTextVisibleParagraphEnd > 0 &&
                        self.activeTextVisibleParagraphEnd < self.inputProxy.string.length &&
                        removed.location >= self.activeTextVisibleParagraphEnd &&
                        (!self.activeTextHasScrollAnchor || self.activeTextScrollAnchorCharacter < removed.location);
                    if (preservesVisibleBody) {
                        NSRect content = NSInsetRect(CjguiComposableRect(replacement, self), 7.0, 6.0);
                        NSString *signature = [self activeTextLayoutSignatureForNode:replacement contentWidth:NSWidth(content)];
                        preservesVisibleBody = [signature isEqualToString:self.activeTextLayoutSignature];
                    }
                    NSTextStorage *storage = self.inputProxy.textStorage;
                    NSString *oldValue = self.inputProxy.string ?: @"";
                    NSString *insertedText = [replacementValue substringWithRange:inserted];
                    BOOL mayReuseUnaffectedTiles = !preservesVisibleBody &&
                        replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
                        !self.activeTextTexturePreparationFailed &&
                        previousActive.textTileTextures.count > 1 &&
                        previousActive.node.x == replacement.node.x && previousActive.node.y == replacement.node.y &&
                        previousActive.node.width == replacement.node.width &&
                        previousActive.node.height == replacement.node.height &&
                        previousActive.node.clipX == replacement.node.clipX &&
                        previousActive.node.clipY == replacement.node.clipY &&
                        previousActive.node.clipWidth == replacement.node.clipWidth &&
                        previousActive.node.clipHeight == replacement.node.clipHeight &&
                        removed.location < self.activeTextVisibleParagraphEnd &&
                        CjguiPlainAsciiEditSpan(oldValue, removed) &&
                        CjguiPlainAsciiEditSpan(replacementValue, inserted);
                    NSRange oldParagraph = NSMakeRange(0, 0);
                    NSRect oldParagraphRect = NSZeroRect;
                    if (mayReuseUnaffectedTiles && oldValue.length > 0) {
                        oldParagraph = [oldValue paragraphRangeForRange:NSMakeRange(MIN(removed.location, oldValue.length - 1), 0)];
                        mayReuseUnaffectedTiles = oldParagraph.length > 0 && oldParagraph.length <= 1024 &&
                            CjguiPlainAsciiParagraph(oldValue, oldParagraph);
                        if (mayReuseUnaffectedTiles) {
                            NSLayoutManager *layout = self.inputProxy.layoutManager;
                            [self ensureActiveLayoutForCharacterRange:oldParagraph layoutManager:layout];
                            NSRange glyphs = [layout glyphRangeForCharacterRange:oldParagraph actualCharacterRange:NULL];
                            oldParagraphRect = [layout boundingRectForGlyphRange:glyphs
                                                               inTextContainer:self.inputProxy.textContainer];
                            mayReuseUnaffectedTiles = !NSIsEmptyRect(oldParagraphRect);
                        }
                    }
                    NSRange oldSelection = self.inputProxy.selectedRange;
                    self.applyingProjection = YES;
                    [storage replaceCharactersInRange:removed withString:insertedText];
                    // NSTextStorage can inherit the adjacent fallback font at
                    // the splice. Seed only newly inserted text from the
                    // style-owned base; fallback resolution below handles the
                    // composed boundary and preserves all untouched runs.
                    if (inserted.length > 0 && replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                        [storage setAttributes:self.inputProxy.typingAttributes range:inserted];
                    }
                    NSUInteger newLocation = CjguiMapCharacterAfterReplacement(oldSelection.location, removed, inserted.length);
                    NSUInteger newEnd = CjguiMapCharacterAfterReplacement(NSMaxRange(oldSelection), removed, inserted.length);
                    NSUInteger limit = replacementValue.length;
                    newLocation = MIN(newLocation, limit);
                    newEnd = MIN(MAX(newEnd, newLocation), limit);
                    self.inputProxy.selectedRange = CjguiComposedSelection(replacementValue, newLocation, newEnd);
                    self.applyingProjection = NO;
                    if (mayReuseUnaffectedTiles && replacementValue.length > 0) {
                        NSRange newParagraph = [replacementValue paragraphRangeForRange:
                            NSMakeRange(MIN(inserted.location, replacementValue.length - 1), 0)];
                        if (newParagraph.length > 0 && newParagraph.length <= 1024 &&
                            CjguiPlainAsciiParagraph(replacementValue, newParagraph)) {
                            NSLayoutManager *layout = self.inputProxy.layoutManager;
                            [self ensureActiveLayoutForCharacterRange:newParagraph layoutManager:layout];
                            NSRange glyphs = [layout glyphRangeForCharacterRange:newParagraph actualCharacterRange:NULL];
                            NSRect newParagraphRect = [layout boundingRectForGlyphRange:glyphs
                                                                      inTextContainer:self.inputProxy.textContainer];
                            if (!NSIsEmptyRect(newParagraphRect) &&
                                fabs(NSMinY(oldParagraphRect) - NSMinY(newParagraphRect)) < 0.25 &&
                                fabs(NSHeight(oldParagraphRect) - NSHeight(newParagraphRect)) < 0.25) {
                                NSRect content = NSInsetRect(CjguiComposableRect(replacement, self), 7.0, 6.0);
                                CGFloat scroll = [self multilineScrollOffsetForNode:replacement];
                                NSRect affected = NSUnionRect(oldParagraphRect, newParagraphRect);
                                affected = NSInsetRect(affected, -4.0, -2.0);
                                self.activeTextDirtyVisibleRect = NSOffsetRect(affected, NSMinX(content),
                                                                             NSMinY(content) - scroll);
                                self.activeTextDirtyVisibleRectValid = YES;
                            }
                        }
                    }
                    if (!preservesVisibleBody) self.activeTextBodyGeneration += 1;
                    if (replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                        self.activeTextFallbackHasPendingEdit = NO;
                        [self remapActiveTextFallbackDirtyRangeForEditRange:removed replacementLength:inserted.length];
                        // Scoped invalidation: only the composed-aligned span
                        // the edit actually touched re-runs font fallback.
                        NSRange affected = [self fallbackAffectedRangeAfterEditAt:removed.location
                                                                replacementLength:inserted.length
                                                                            value:replacementValue];
                        [self markActiveTextFallbackRunsDirtyForRange:affected];
                        if (self.activeTextHasScrollAnchor) {
                            self.activeTextScrollAnchorCharacter = MIN(limit,
                                CjguiMapCharacterAfterReplacement(self.activeTextScrollAnchorCharacter, removed, inserted.length));
                        }
                    } else {
                        self.activeTextLayoutSignature = nil;
                    }
                    self.activeTextLayoutNeedsVisibleGlyphs = YES;
                    self.activeTextHasExactContentHeight = NO;
                    self.activeTextKnownContentHeight = 0.0;
                    localApplied = YES;
#ifdef CJGUI_INTERNAL_TESTING
                    if (CjguiTestVerboseGlyphDiagnosticsEnabled()) {
                        NSLog(@"cjgui: projection local replace removed=%@ inserted_len=%lu affected=[%@]",
                              NSStringFromRange(removed), (unsigned long)inserted.length,
                              NSStringFromRange(NSMakeRange(removed.location, inserted.length)));
                    }
#endif
                }
                // Reassigning an equal, sorted NSRange loses TextKit's active
                // end. A retained ordinary field with unchanged text can keep
                // its live selection through a geometry-only publication.
                BOOL keepsLiveSingleLineRange = !textChanged && previousFocusWasCurrent &&
                    replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
                    replacement.node.isReadOnly == 0 && previousActive.node.isReadOnly == 0 &&
                    replacement.node.inputScope == previousActive.node.inputScope &&
                    (replacement.semanticBindingKey == previousActive.semanticBindingKey ||
                     [replacement.semanticBindingKey isEqualToString:previousActive.semanticBindingKey]) &&
                    responder == self.inputHost && CjguiInputProxyIsFirstResponder(self) &&
                    self.inputProxy.selectedRange.length != 0;
                if (!localApplied && !keepsLiveSingleLineRange) {
                    self.applyingProjection = YES;
                    if (textChanged) self.inputProxy.string = replacementValue;
                    NSUInteger start = MIN(self.inputProxy.selectedRange.location, self.inputProxy.string.length);
                    NSUInteger end = MIN(NSMaxRange(self.inputProxy.selectedRange), self.inputProxy.string.length);
                    self.inputProxy.selectedRange = NSMakeRange(start, end - start);
                    self.applyingProjection = NO;
                    if (textChanged) {
                        self.activeTextLayoutSignature = nil;
                        self.activeTextBodyGeneration += 1;
                        self.activeTextVisibleParagraphEnd = 0;
                        if (replacement.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                            self.activeTextFallbackHasPendingEdit = NO;
                            [self markActiveTextFallbackRunsDirtyForWholeValue];
                        }
                        self.activeTextLayoutNeedsVisibleGlyphs = YES;
                        self.activeTextHasExactContentHeight = NO;
                        self.activeTextKnownContentHeight = 0.0;
                    }
                }
                if (textChanged) {
                    [self postAccessibilityValueChangedForNode:replacement];
                    [self postAccessibilitySelectionChangedForNode:replacement];
                }
            }
            }
        } else if (previousActive && !CjguiComposableNodeIsTextInput(previousActive.node.nodeKind) &&
                   [self survivingScrollScopeForRemovedNode:previousActive]) {
            // The focused non-text control (a tree/list row) left the projection
            // - for example a keyboard collapse removed exactly the focused row.
            // Re-anchor the native focus to the surviving list/scroll scope that
            // contained it instead of dropping every later key: the owner keeps
            // its own model focus, and without a native focus the very next
            // arrow key would be discarded before it reached that model.
            CJGuiInternalComposableSceneNode *scope = [self survivingScrollScopeForRemovedNode:previousActive];
            self.activeNodeIndex = scope.index;
            self.activeNodeId = scope.node.nodeId;
            self.activeNodeResourceId = scope.node.resourceId;
            self.activeNodeKind = scope.node.nodeKind;
            self.activeProjectionVersion = scope.node.projectionVersion;
            self.applyingProjection = YES;
            if (self.inputProxy.hasMarkedText) [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
            self.inputProxy.editable = NO;
            self.inputProxy.string = @""; self.inputProxy.selectedRange = NSMakeRange(0, 0);
            self.applyingProjection = NO;
            self.activeTextLayoutSignature = nil;
            self.activeTextFallbackRunsDirty = NO;
            self.activeTextFallbackNeedsFullRefresh = NO;
            self.activeTextFallbackHasDirtyRange = NO;
            self.activeTextFallbackHasPendingEdit = NO;
            self.activeTextBaseFont = nil;
            self.inputProxyAssignedBaseFont = nil;
            self.activeTextTextureRetryKey = nil;
            self.activeTextTextureRetryCount = 0;
            self.activeTextTexturePreparationFailed = NO;
            self.activeTextLayoutNeedsVisibleGlyphs = NO;
            self.activeTextHasExactContentHeight = NO;
            self.activeTextKnownContentHeight = 0.0;
        } else {
            self.activeNodeIndex = NSNotFound; self.activeNodeId = 0; self.activeProjectionVersion = 0;
            self.activeNodeResourceId = -1; self.activeNodeKind = 0;
            if (getenv("CJGUI_DRAG_EDGE_TRACE"))
                fprintf(stderr, "CJGUI_DRAG_CLEAR site=active_node_teardown\n");
            [self clearDraggingSelection];
            self.applyingProjection = YES;
            if (self.inputProxy.hasMarkedText) [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
            self.inputProxy.string = @""; self.inputProxy.selectedRange = NSMakeRange(0, 0);
            self.applyingProjection = NO;
            self.activeTextLayoutSignature = nil;
            self.activeTextFallbackRunsDirty = NO;
            self.activeTextFallbackNeedsFullRefresh = NO;
            self.activeTextFallbackHasDirtyRange = NO;
            self.activeTextFallbackHasPendingEdit = NO;
            self.activeTextBaseFont = nil;
            self.inputProxyAssignedBaseFont = nil;
            self.activeTextTextureRetryKey = nil;
            self.activeTextTextureRetryCount = 0;
            self.activeTextTexturePreparationFailed = NO;
            self.activeTextLayoutNeedsVisibleGlyphs = NO;
            self.activeTextHasExactContentHeight = NO;
            self.activeTextKnownContentHeight = 0.0;
            [self.window makeFirstResponder:nil];
            [self postAccessibilityFocusChangedForNode:nil];
        }
    }
    CjguiTraceOwnerPhase(self.session.rendererSessionToken, "projection.input_admission", ownerInputStarted);
#ifdef CJGUI_INTERNAL_TESTING
    self.testProjectionInputMicros += CjguiMonotonicMicros() - inputStarted;
    // The projection reason must be set BEFORE the refresh consumes it: the
    // refresh's rasters call CjguiRecordTextWork with this reason, so setting
    // it only afterwards meant a projection-driven refresh was always
    // recorded as Unknown.
    if (self.testActiveTextWorkReason == CjguiInternalTextWorkReasonUnknown) {
        if (projectionGeometryChanged) {
            self.testActiveTextWorkReason = CjguiInternalTextWorkReasonProjectionGeometry;
        } else if (projectionExternalContentChanged) {
            self.testActiveTextWorkReason = CjguiInternalTextWorkReasonExternalProjectionContent;
        }
    }
    uint64_t refreshStarted = CjguiMonotonicMicros();
#endif
    uint64_t ownerRefreshStarted = cjgui_internal_renderer_owner_trace_ns();
    NSArray<NSValue *> *submittedSelection = ordinaryMultiline.textSelectionRects ?: @[];
    NSRect submittedCaret = ordinaryMultiline ? ordinaryMultiline.textCaretRect : NSZeroRect;
    [self refreshGpuTextForActiveInput];
    if (self.session.installedRangeBasis.selectionTransferId)
        (void)[self refreshInstalledSourceSelectionDecorationsForCurrentNode];
    CjguiTraceOwnerPhase(self.session.rendererSessionToken, "projection.refresh_gpu_text", ownerRefreshStarted);
#ifdef CJGUI_INTERNAL_TESTING
    self.testProjectionRefreshMicros += CjguiMonotonicMicros() - refreshStarted;
    // Scoped to the work interval: once the refresh consumed the reason, a
    // leftover projection reason must not attach to unrelated work later.
    if (self.testActiveTextWorkReason == CjguiInternalTextWorkReasonProjectionGeometry ||
        self.testActiveTextWorkReason == CjguiInternalTextWorkReasonExternalProjectionContent) {
        self.testActiveTextWorkReason = CjguiInternalTextWorkReasonUnknown;
    }
#endif
    [self applyCaretBlinkPaintState];
    [self scheduleCaretBlink];
    [self setNeedsDisplay:YES];
    // The just-submitted candidate can omit selection paint or carry its old
    // geometry. The ordinary proxy survived acceptance and recomputed the
    // decoration above. Publish that change even for a nonblinking range.
    if (ordinaryMultiline && CjguiInputProxyIsFirstResponder(self) &&
        !self.activeTextTexturePreparationFailed &&
        (![submittedSelection isEqualToArray:ordinaryMultiline.textSelectionRects ?: @[]] ||
         !NSEqualRects(submittedCaret, ordinaryMultiline.textCaretRect))) {
        [self scheduleAcceptedScenePresent];
    }
}
// The surviving list/scroll scope that contained a node of the previous
// projection, or nil when nothing of that scope remains. Used to keep keyboard
// navigation alive when the focused row itself was removed by the same update.
