// Focus installation, active text viewport and candidate-window geometry.

- (void)prepareInactiveTextResourceForFocusChange:(CJGuiInternalComposableSceneNode *)node {
    if (!node || !CjguiComposableNodeIsTextInput(node.node.nodeKind)) return;
    CjguiClearComposableTextDecorations(node);
    NSString *displayText = CjguiComposableGpuTextValue(node);
    if (displayText.length == 0 || node.node.textAlpha <= 0.0) {
        node.textTexture = nil;
        node.textTileTextures = nil;
        node.textTileRects = nil;
        node.textTextureCacheKey = @"";
        node.textTextureSourceCredential = nil; node.textVisibilityRasterLayout = nil;
        node.textTextureByteCount = 0;
        node.textTextureRect = NSZeroRect;
        return;
    }
    CJGuiInternalMetalView *metalView = self.session.view;
    if (!metalView) return;
    CGFloat scale = [metalView currentBackingScale];
    scale = MAX(1.0, scale);
    // Focus is a visible-state boundary. Convert the old active resource to
    // its caret-free static form now, rather than charging that work to a
    // later owner acknowledgement for a different input.
    //
    // That conversion still REPLACES a scene-owned derived resource, so it
    // takes the same pre-raster admission the focused multiline path uses:
    // plan first, admit against the accepted-scene budget, reuse on a key
    // match, and keep the previous resource when admission or preparation
    // fails. The old texture remains a safe caret-free-enough fallback (the
    // decorations were cleared above and are separate geometry); it converges
    // to the exact static form on the next legal commit or retry instead of
    // ever pushing the scene past its resource cap.
    NSRect textureRect = CjguiComposableTextTextureRectForNode(node);
    if (NSIsEmptyRect(textureRect)) {
        // A fully clipped node cannot contribute pixels; drop the resource.
        CjguiReleaseComposableTextResource(node);
        return;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(textureRect,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0) {
        CjguiReleaseComposableTextResource(node);
        return;
    }
    NSString *key = CjguiComposableTextTextureKey(node, scale, scale, displayText, textureRect);
    if (key.length == 0) return;
    if ((node.textTexture || node.textTileTextures.count > 0) &&
        [node.textTextureCacheKey isEqualToString:key] &&
        node.textTextureByteCount == plannedBytes) {
        // The active resource already matches the exact static form.
        return;
    }
    if (!CjguiComposableTextTextureFitsSceneBudget(self.session, self.nodes, node, plannedBytes, 0)) {
        // Over the accepted-scene cap: keep the previous resource and its
        // bytes. Refusing the conversion is the same bounded recovery the
        // focused paths use; it never installs a half state silently.
        return;
    }
    (void)CjguiComposableTextTexture(metalView, node, scale, scale, displayText
#ifdef CJGUI_INTERNAL_TESTING
                                      , CjguiInternalTextWorkReasonStaticCandidate
#endif
                                      );
}
- (void)recordInstalledRangeReceiptForNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalSession *ctx = self.session;
    CjguiInstalledRangeState *candidate = ctx.installedRangeCandidate;
    CjguiInstalledRangeState *handoff = ctx.sourceHandoffCandidate;
    if (!ctx || (!candidate && !handoff) || !node || !ctx.window ||
        ctx.sessionGeneration == 0 || ctx.composableSceneVersion == 0 ||
        node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        self.activeNodeId != node.node.nodeId || self.activeNodeResourceId != node.node.resourceId ||
        self.activeNodeKind != node.node.nodeKind || !CjguiInputProxyIsFirstResponder(self) ||
        self.inputProxy.hasMarkedText || self.compositionTerminalInFlight ||
        ctx.installedRangeProxyGeneration == UINT64_MAX) return;
    if (candidate && !ctx.installedRangeProvisional &&
        ctx.sessionGeneration == candidate.candidate.rendererSessionGeneration &&
        ctx.composableSceneVersion == candidate.candidate.installedSceneVersion &&
        ctx.ownedTextSessionBindingEpoch == candidate.candidate.bindingEpoch &&
        ctx.ownedTextSessionNodeId == candidate.candidate.nodeId &&
        ctx.ownedTextSessionResourceId == candidate.candidate.resourceId &&
        node.node.nodeId == candidate.candidate.nodeId && node.node.resourceId == candidate.candidate.resourceId) {
        candidate.proxy = self.inputProxy;
        candidate.proxyGeneration = ++ctx.installedRangeProxyGeneration;
        candidate.selectionRevision = self.installedRangeSelectionRevision;
        candidate.actualSelectionStart16 = (uint32_t)MIN(self.inputProxy.selectedRange.location, UINT32_MAX);
        candidate.actualSelectionEnd16 = (uint32_t)MIN(NSMaxRange(self.inputProxy.selectedRange), UINT32_MAX);
        candidate.hasReceipt = YES;
        candidate.active = NO;
        ctx.installedRangeProvisional = candidate;
        ctx.installedRangeCandidate = nil;
#ifdef CJGUI_INTERNAL_TESTING
        ctx.testJointReceiptCalls++;
#endif
        CjguiTraceJointInstallation(ctx,"legacy_receipt",candidate.candidate.nonce);
        return;
    }
    if (!handoff || ctx.sourceHandoffProvisional ||
        ctx.sessionGeneration != handoff.candidate.rendererSessionGeneration ||
        ctx.composableSceneVersion != handoff.candidate.installedSceneVersion ||
        ctx.ownedTextSessionBindingEpoch != handoff.handoffExpectedBindingEpoch ||
        ctx.ownedTextSessionNodeId != handoff.handoffExpectedNodeId ||
        ctx.ownedTextSessionResourceId != handoff.handoffExpectedResourceId ||
        ctx.ownedTextSessionNodeKind != handoff.handoffExpectedNodeKind ||
        ctx.ownedTextSourceNodeId != handoff.candidate.nodeId ||
        ctx.ownedTextSourceResourceId != handoff.candidate.resourceId ||
        node.node.nodeId != handoff.candidate.nodeId || node.node.resourceId != handoff.candidate.resourceId)
        return;
    NSData *actual = [self.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!actual || ![actual isEqualToData:handoff.sourceUtf8]) return;
    handoff.proxy = self.inputProxy;
    handoff.proxyGeneration = ++ctx.installedRangeProxyGeneration;
    handoff.selectionRevision = self.installedRangeSelectionRevision;
    handoff.actualSelectionStart16 = (uint32_t)MIN(self.inputProxy.selectedRange.location, UINT32_MAX);
    handoff.actualSelectionEnd16 = (uint32_t)MIN(NSMaxRange(self.inputProxy.selectedRange), UINT32_MAX);
    handoff.hasReceipt = YES;
    handoff.active = NO;
    ctx.sourceHandoffProvisional = handoff;
    ctx.sourceHandoffCandidate = nil;
}

- (BOOL)installInputProxyForNode:(CJGuiInternalComposableSceneNode *)node
                       sameNode:(BOOL)isSameNode selection:(NSRange)selection {
    return [self installInputProxyForNode:node sameNode:isSameNode selection:selection
        preservingCurrentFirstResponder:NO];
}
- (BOOL)installInputProxyForNode:(CJGuiInternalComposableSceneNode *)node
                       sameNode:(BOOL)isSameNode selection:(NSRange)selection
    preservingCurrentFirstResponder:(BOOL)preserve {
    BOOL isMultiline = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    uint64_t proxyPropertiesStarted = cjgui_internal_renderer_owner_trace_ns();
    uint64_t propertyStarted = proxyPropertiesStarted;
    self.applyingProjection = YES;
    self.inputProxy.textContainer.maximumNumberOfLines = isMultiline ? 0 : 1;
    self.inputProxy.textContainer.lineBreakMode = isMultiline ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
    self.inputProxy.verticallyResizable = NO;
    self.inputProxy.horizontallyResizable = NO;
    self.inputProxy.editable = node.node.isReadOnly == 0;
    self.inputProxy.selectable = YES;
    // Never let AppKit's text/scroll controls become an independent visual
    // surface. They remain first-responder/IME adapters only; drawRect owns
    // both inactive and active document rows from the composable snapshot.
    self.inputScrollProxy.alphaValue = 0.01;
    self.inputProxy.alphaValue = 0.01;
    CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.proxy_properties.container_flags", propertyStarted);
    propertyStarted = cjgui_internal_renderer_owner_trace_ns();
    // The platform text view is a hidden first-responder/IME adapter whose
    // storage supplies glyph pixels for the derived textures. Its base colour
    // stays OPAQUE; `node.textAlpha` is the dynamic paint multiplier applied
    // once at encode time and must not be baked into the storage here.
    self.inputProxy.textColor = [NSColor colorWithSRGBRed:node.node.textRed
                                                    green:node.node.textGreen
                                                    blue:node.node.textBlue
                                                    alpha:1.0];
    CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.proxy_properties.color", propertyStarted);
    if (!isSameNode) {
        if (self.inputProxy.hasMarkedText) [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
        propertyStarted = cjgui_internal_renderer_owner_trace_ns();
        self.inputProxy.string = node.value ?: @"";
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.proxy_properties.body", propertyStarted);
        propertyStarted = cjgui_internal_renderer_owner_trace_ns();
        self.inputProxy.selectedRange = selection.location == NSNotFound
            ? NSMakeRange(self.inputProxy.string.length, 0) : selection;
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.proxy_properties.selection", propertyStarted);
        // The awaited edit belonged to the editor being left; this node's own value is now
        // installed above, so the new focus starts from the projection's truth.
        self.activeLocalEditAwaitingOwner = NO;
        self.activeLocalEditProjectionVersion = 0;
        self.activeTextLayoutSignature = nil;
        self.activeTextRunsSignature = nil;
        self.activeTextBodyGeneration += 1;
        self.activeTextVisibleParagraphEnd = 0;
        self.activeTextFallbackHasPendingEdit = NO;
        self.activeTextBaseFont = nil;
        self.inputProxyAssignedBaseFont = nil;
        self.activeTextTextureRetryKey = nil;
        self.activeTextTextureRetryCount = 0;
        self.activeTextTexturePreparationFailed = NO;
        [self markActiveTextFallbackRunsDirtyForWholeValue];
        self.activeTextLayoutNeedsVisibleGlyphs = YES;
        // The character anchor belonged to the old body. The new proxy
        // starts from the accepted node's own document scroll offset.
        self.activeTextHasScrollAnchor = NO;
        self.activeTextHasExactContentHeight = NO;
        self.activeTextKnownContentHeight = 0.0;
    }
    if (isSameNode && selection.location != NSNotFound) self.inputProxy.selectedRange = selection;
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus.proxy_properties.same_node" : "focus.proxy_properties.new_node",
        proxyPropertiesStarted);
    self.multilineScrollOffset = [self multilineScrollOffsetForNode:node];
    uint64_t positionStarted = cjgui_internal_renderer_owner_trace_ns();
    [self positionInputProxyForNode:node];
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus.position_input_proxy.same_node" : "focus.position_input_proxy.new_node",
        positionStarted);
    uint64_t responderStarted = cjgui_internal_renderer_owner_trace_ns();
    BOOL madeFirstResponder = self.detachedSourcePreparation ? YES : preserve
        ? CjguiInputProxyIsFirstResponder(self)
        : [self activateInputHost];
    self.applyingProjection = NO;
    if (!self.detachedSourcePreparation && madeFirstResponder && CjguiInputProxyIsFirstResponder(self))
        [self recordInstalledRangeReceiptForNode:node];
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus.input_first_responder.same_node" : "focus.input_first_responder.new_node",
        responderStarted);
    return madeFirstResponder;
}
- (void)focusNode:(CJGuiInternalComposableSceneNode *)node enqueue:(BOOL)enqueue {
    (void)[self focusNode:node enqueue:enqueue selection:NSMakeRange(NSNotFound, 0)];
}
- (BOOL)focusNode:(CJGuiInternalComposableSceneNode *)node enqueue:(BOOL)enqueue selection:(NSRange)selection {
    return [self focusNode:node enqueue:enqueue selection:selection revealSelection:YES];
}
- (BOOL)focusNode:(CJGuiInternalComposableSceneNode *)node enqueue:(BOOL)enqueue
    selection:(NSRange)selection revealSelection:(BOOL)revealSelection {
    uint64_t focusPhaseStarted = cjgui_internal_renderer_owner_trace_ns();
    // A pending delta belongs to the previous focused editor only.
    self.activeTextRangeEditPending = NO;
    BOOL isSameNode = self.activeNodeId == node.node.nodeId && self.activeNodeResourceId == node.node.resourceId &&
        self.activeNodeKind == node.node.nodeKind;
    if(!isSameNode && !self.detachedSourcePreparation) {
        if (self.session.residentTextSource) {
            self.session.residentTextSource=nil;
            self.sourceInputParked=NO;
        }
        CjguiCommandTextContext *command=self.session.commandTextContext;
        BOOL capturedCommandFocus=command.valid && command.capturingFocus &&
            command.origin.targetNodeId==node.node.nodeId && command.origin.targetResourceId==node.node.resourceId &&
            command.origin.targetNodeKind==node.node.nodeKind && CjguiCommandContextOwnsResidentSource(self.session,NO);
        if (!capturedCommandFocus) {
            if (self.session.commandTraceAttemptTarget==node.node.nodeId)
                CjguiRecordCommandFirstFailure(self.session,node.node.nodeId,"FOCUS",
                    !command.valid ? "captured_context_unavailable" : !command.capturingFocus ? "capture_window_closed" :
                    command.origin.targetNodeId!=node.node.nodeId ? "target_node" :
                    command.origin.targetResourceId!=node.node.resourceId ? "target_resource" :
                    command.origin.targetNodeKind!=node.node.nodeKind ? "target_kind" : "resident_source_predicate",NO,NO);
            CjguiRetireCommandTextContext(self.session,"unrelated_focus_changed");
            self.session.sourceCompositionChoiceEpoch++;
            CjguiRetireSourceCompositionCommit(self.session,self.session.sourceCompositionContinuation,"text_focus_changed");
            if(self.session.ownerSelectionHandoff)
                CjguiRetireOwnerHandoff(self.session,self.session.ownerSelectionHandoff,"text_focus_changed");
            else if(self.session.caretInputBranch.valid)
                CjguiRejectCaretInputBranch(self.session,self.session.caretInputBranch,"text_focus_changed");
        }
    }
    CJGuiInternalComposableSceneNode *previousActive = nil;
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == self.activeNodeId && candidate.node.resourceId == self.activeNodeResourceId &&
            candidate.node.nodeKind == self.activeNodeKind) {
            previousActive = candidate;
            break;
        }
    }
    BOOL focusScopeChanged = !previousActive || previousActive.node.inputScope != node.node.inputScope;
    if (!isSameNode) {
        uint64_t inactiveStarted = cjgui_internal_renderer_owner_trace_ns();
        [self prepareInactiveTextResourceForFocusChange:previousActive];
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.prepare_inactive_text", inactiveStarted);
    }
    uint32_t kind = node.node.nodeKind;
    // A PRESENTATION text node is also an input target. The product renders its document body as
    // presentation TEXT nodes, and those are exactly where the user types; excluding them meant a
    // click focused only the scene overlay, so the selected input method had no NSTextInputClient
    // to compose into (measured: firstResponder=CJGuiInternalComposableSceneOverlay while real
    // Pinyin key events arrived at the process and no composition ever started).
    BOOL isTextInput = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    BOOL isMultiline = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    self.activeNodeIndex = node.index; self.activeNodeId = node.node.nodeId; self.activeProjectionVersion = node.node.projectionVersion;
    self.activeNodeResourceId = node.node.resourceId; self.activeNodeKind = kind;
    // The AppKit menu is process-global but scope-dependent. A Cangjie layer
    // can move focus only after its scene commits, so refresh the projection
    // at that actual input-boundary transition; background windows never own
    // the current key menu.
    // Cmd-C/V reservation depends on whether the newly focused node is a
    // non-text transfer source/target, not only on its scope.  Rebuild on a
    // real node transition so AppKit never leaves a stale Edit equivalent
    // installed while focus moves between a button and a text proxy.
    if ((focusScopeChanged || !isSameNode) && self.session.window == NSApp.keyWindow) {
        uint64_t menuStarted = cjgui_internal_renderer_owner_trace_ns();
        CjguiRebuildComposableCommandMenuForKeyWindow();
        CjguiTraceOwnerPhase(self.session.rendererSessionToken,
            isSameNode ? "focus.command_menu.same_node" : "focus.command_menu.new_node", menuStarted);
    }
    if (!isTextInput) {
        [self stopCaretBlink];
        // Focus left the text surface: the gesture that was driving the residence is over.
        [self stopDragEdgeScroll];
        if (self.inputProxy.hasMarkedText) {
            self.applyingProjection = YES;
            [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
            self.applyingProjection = NO;
        }
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_DRAG_CLEAR site=focus_non_text\n");
        [self clearDraggingSelection];
        uint64_t responderStarted = cjgui_internal_renderer_owner_trace_ns();
        [self.window makeFirstResponder:self];
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.non_text_first_responder", responderStarted);
        if (enqueue) (void)CjguiEnqueueComposableInteraction(self.session,
                                                              CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS,
                                                              node.index, @"", NSMakeRange(0, 0));
        uint64_t accessibilityStarted = cjgui_internal_renderer_owner_trace_ns();
        [self postAccessibilityFocusChangedForNode:node];
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.non_text_accessibility", accessibilityStarted);
        uint64_t displayStarted = cjgui_internal_renderer_owner_trace_ns();
        [self setNeedsDisplay:YES];
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "focus.non_text_display", displayStarted);
        CjguiTraceOwnerPhase(self.session.rendererSessionToken,
            isSameNode ? "focus_node.same_node" : "focus_node.new_node", focusPhaseStarted);
        return YES;
    }
    BOOL madeFirstResponder = [self installInputProxyForNode:node sameNode:isSameNode
        selection:selection];
    BOOL located = selection.location != NSNotFound && madeFirstResponder &&
        CjguiInputProxyIsFirstResponder(self) && NSEqualRanges(self.inputProxy.selectedRange, selection);
    if (located && revealSelection) [self revealActiveMultilineCaret:node];
    if (enqueue) (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS, node.index, self.inputProxy.string, self.inputProxy.selectedRange);
    uint64_t accessibilityStarted = cjgui_internal_renderer_owner_trace_ns();
    [self postAccessibilityFocusChangedForNode:node];
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus.accessibility.same_node" : "focus.accessibility.new_node",
        accessibilityStarted);
#ifdef CJGUI_INTERNAL_TESTING
    // A focus hand-off can change only caret/selection pixels. It is neither
    // content admission nor an unknown background refresh.
    self.testActiveTextWorkReason = CjguiInternalTextWorkReasonSelectionCaret;
#endif
    uint64_t refreshStarted = cjgui_internal_renderer_owner_trace_ns();
    [self refreshGpuTextForActiveInput];
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus.refresh_gpu_text.same_node" : "focus.refresh_gpu_text.new_node",
        refreshStarted);
    uint64_t caretDisplayStarted = cjgui_internal_renderer_owner_trace_ns();
    if (!isSameNode || located) [self resetCaretBlink];
    else [self scheduleCaretBlink];
    [self setNeedsDisplay:YES];
    if (located && !self.activeTextTexturePreparationFailed) [self scheduleAcceptedScenePresent];
#ifdef CJGUI_INTERNAL_TESTING
    [self testLogCaretBlinkSnapshot:@"focus_exit" focusResult:madeFirstResponder ? 1 : 0];
#endif
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus.caret_display_tail.same_node" : "focus.caret_display_tail.new_node",
        caretDisplayStarted);
    CjguiTraceOwnerPhase(self.session.rendererSessionToken,
        isSameNode ? "focus_node.same_node" : "focus_node.new_node", focusPhaseStarted);
    return selection.location == NSNotFound ? madeFirstResponder : located;
}
- (NSString *)multilineViewportKeyForNode:(CJGuiInternalComposableSceneNode *)node {
    // Reading viewport belongs to the document identity, not to the transient
    // node that projects it. Node ids may be re-created across an object/
    // detail switch, so prefer the caller's stable semantic id plus the
    // resource owner. `s:` and `n:` prefixes keep the two identities apart.
    NSString *key = node.semanticId.length > 0
        ? [NSString stringWithFormat:@"s:%@:%lld", node.semanticId, node.node.resourceId]
        : [NSString stringWithFormat:@"n:%llu:%lld", node.node.nodeId, node.node.resourceId];
    if (getenv("CJGUI_MULTILINE_KEY_TRACE"))
        fprintf(stderr, "CJGUI_ML_KEY node=%llu res=%lld sem=%s key=%s\n",
            (unsigned long long)node.node.nodeId, (long long)node.node.resourceId,
            node.semanticId.UTF8String ?: "", key.UTF8String);
    return key;
}
- (CGFloat)multilineScrollOffsetForNode:(CJGuiInternalComposableSceneNode *)node {
    NSNumber *value = self.multilineScrollOffsets[[self multilineViewportKeyForNode:node]];
    return value ? value.doubleValue : 0.0;
}
- (void)setMultilineScrollOffset:(CGFloat)offset forNode:(CJGuiInternalComposableSceneNode *)node {
    CGFloat bounded=MAX(0.0,offset);
    NSString *key=[self multilineViewportKeyForNode:node];
    NSNumber *prior=self.multilineScrollOffsets[key];
    CGFloat previous=prior?prior.doubleValue:0.0;
    self.multilineScrollOffsets[key] = @(bounded);
    node.multilineTextureScroll = bounded;
    if (getenv("CJGUI_MULTILINE_KEY_TRACE"))
        fprintf(stderr, "CJGUI_ML_SET key=%s prev=%.2f next=%.2f node=%llu\n",
            key.UTF8String, previous, bounded, (unsigned long long)node.node.nodeId);
    if(previous!=bounded) CjguiBumpCoordinateLifetimeForSession(self.session);
    if (node.node.nodeId == self.activeNodeId && node.node.resourceId == self.activeNodeResourceId &&
        node.node.nodeKind == self.activeNodeKind) {
        self.multilineScrollOffset = bounded;
    }
}
- (void)ensureActiveLayoutForCharacterRange:(NSRange)range layoutManager:(NSLayoutManager *)layoutManager {
    if (!layoutManager || range.location == NSNotFound) return;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
    self.activeTextLayoutTrace.firstUnlaidBefore = (uint64_t)layoutManager.firstUnlaidCharacterIndex;
#endif
    [layoutManager ensureLayoutForCharacterRange:range];
    self.activeTextRangeLayoutCount += 1;
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.characterEnsureCount += 1;
    self.activeTextLayoutTrace.characterEnsureMicros += CjguiMonotonicMicros() - started;
    self.activeTextLayoutTrace.firstUnlaidAfter = (uint64_t)layoutManager.firstUnlaidCharacterIndex;
#endif
}
- (void)ensureActiveLayoutForBoundingRect:(NSRect)rect container:(NSTextContainer *)container layoutManager:(NSLayoutManager *)layoutManager {
    if (!layoutManager || !container || NSIsEmptyRect(rect)) return;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    [layoutManager ensureLayoutForBoundingRect:rect inTextContainer:container];
    self.activeTextRangeLayoutCount += 1;
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.boundingEnsureCount += 1;
    self.activeTextLayoutTrace.boundingEnsureMicros += CjguiMonotonicMicros() - started;
#endif
}
- (void)ensureActiveFullLayoutForContainer:(NSTextContainer *)container layoutManager:(NSLayoutManager *)layoutManager {
    if (!layoutManager || !container) return;
    [layoutManager ensureLayoutForTextContainer:container];
    self.activeTextFullLayoutCount += 1;
}
- (NSUInteger)activeGlyphIndexForCharacter:(NSUInteger)character layoutManager:(NSLayoutManager *)layoutManager {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:character];
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.glyphIndexCount += 1;
    self.activeTextLayoutTrace.glyphIndexMicros += CjguiMonotonicMicros() - started;
#endif
    return glyph;
}
- (NSRect)activeLineFragmentForGlyph:(NSUInteger)glyph layoutManager:(NSLayoutManager *)layoutManager {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    NSRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.lineFragmentCount += 1;
    self.activeTextLayoutTrace.lineFragmentMicros += CjguiMonotonicMicros() - started;
#endif
    return line;
}
- (NSPoint)activeGlyphLocation:(NSUInteger)glyph layoutManager:(NSLayoutManager *)layoutManager {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    NSPoint location = [layoutManager locationForGlyphAtIndex:glyph];
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.glyphLocationCount += 1;
    self.activeTextLayoutTrace.glyphLocationMicros += CjguiMonotonicMicros() - started;
#endif
    return location;
}
- (void)positionInputProxyForNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node) return;
    if (self.sourceInputParked && !self.detachedSourcePreparation) return;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    NSRect textRect = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    CGFloat width = MAX(1.0, NSWidth(textRect));
    CGFloat height = MAX(1.0, NSHeight(textRect));
    BOOL isMultiline = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    NSRect proxyFrame = NSMakeRect(0, 0, width, height);
    NSSize containerSize = NSMakeSize(width, isMultiline ? CGFLOAT_MAX : height);
    NSFont *font = CjguiComposableFont(node);
    NSRect parkedProxyFrame = NSMakeRect(-2.0, -2.0, 1.0, 1.0);
    BOOL sameScrollFrame = NSEqualRects(self.inputScrollProxy.frame, parkedProxyFrame);
    BOOL sameMaximumLines = self.inputProxy.textContainer.maximumNumberOfLines == (isMultiline ? 0 : 1);
    BOOL sameLineBreak = self.inputProxy.textContainer.lineBreakMode == (isMultiline ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail);
    BOOL sameContainerSize = NSEqualSizes(self.inputProxy.textContainer.containerSize, containerSize);
    BOOL sameHeightTracks = self.inputProxy.textContainer.heightTracksTextView == !isMultiline;
    BOOL sameMinSize = NSEqualSizes(self.inputProxy.minSize, NSMakeSize(width, height));
    BOOL sameMaxSize = NSEqualSizes(self.inputProxy.maxSize, NSMakeSize(width, height));
    BOOL sameProxyFrame = NSEqualRects(self.inputProxy.frame, proxyFrame);
    BOOL sameFont = [self.inputProxy.font isEqual:font];
    // NSTextView's font getter can report the first character's resolved
    // fallback (for example PingFang) rather than the style base (system
    // font).  Once the active multiline document has established that base,
    // treating that expected getter difference as a reason to assign `font`
    // again replaces every per-character fallback run just after a local
    // owner acknowledgement.  Preserve those runs only when both the active
    // layout base and the last deliberately assigned proxy base match.  The
    // second condition keeps a real style change visible even if preparation
    // has already adopted its new active base; initial focus, a rebind, an
    // empty field, and a style change still take the normal assignment path.
    BOOL proxyBaseMatches = self.inputProxyAssignedBaseFont && [self.inputProxyAssignedBaseFont isEqual:font];
    BOOL preservesActiveMultilineFontRuns = isMultiline && self.inputProxy.textStorage.length > 0 &&
        self.activeTextBaseFont && [self.activeTextBaseFont isEqual:font] && proxyBaseMatches;
    BOOL needsFontAssignment = !sameFont && !preservesActiveMultilineFontRuns;
    if (isMultiline && !proxyBaseMatches) needsFontAssignment = YES;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t sameWrites = (sameScrollFrame ? 1 : 0) + (sameMaximumLines ? 1 : 0) +
        (sameLineBreak ? 1 : 0) + (sameContainerSize ? 1 : 0) + (sameHeightTracks ? 1 : 0) +
        (sameMinSize ? 1 : 0) + (sameMaxSize ? 1 : 0) + (sameProxyFrame ? 1 : 0) + (needsFontAssignment ? 0 : 1);
    uint64_t changedMask = (sameScrollFrame ? 0 : 1) | (sameMaximumLines ? 0 : 2) |
        (sameLineBreak ? 0 : 4) | (sameContainerSize ? 0 : 8) | (sameHeightTracks ? 0 : 16) |
        (sameMinSize ? 0 : 32) | (sameMaxSize ? 0 : 64) | (sameProxyFrame ? 0 : 128) | (needsFontAssignment ? 256 : 0);
    self.activeTextLayoutTrace.positionFirstUnlaidBefore = (uint64_t)self.inputProxy.layoutManager.firstUnlaidCharacterIndex;
#endif
    // Keep the input view attached (and therefore eligible for the macOS
    // text service) without laying it out as a second, visible editor.
    if (!sameScrollFrame) self.inputScrollProxy.frame = parkedProxyFrame;
    if (!sameMaximumLines) self.inputProxy.textContainer.maximumNumberOfLines = isMultiline ? 0 : 1;
    if (!sameLineBreak) self.inputProxy.textContainer.lineBreakMode = isMultiline ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
    if (!sameContainerSize) self.inputProxy.textContainer.containerSize = containerSize;
    if (!sameHeightTracks) self.inputProxy.textContainer.heightTracksTextView = !isMultiline;
    if (!sameMinSize) self.inputProxy.minSize = NSMakeSize(width, height);
    if (!sameMaxSize) self.inputProxy.maxSize = NSMakeSize(width, height);
    if (!sameProxyFrame) self.inputProxy.frame = proxyFrame;
    // Keep the client's TEXT in sync with the active node.
    //
    // Measured: in source mode the active client (the hidden proxy) reported proxyLen=0 and
    // selected=0+0 while the editor node held the document, so every IME offset the client
    // handed the product was meaningless and the resulting edit was (correctly) rejected as
    // `not_utf8_boundary`. Geometry alone is not an input context: the text and the selection
    // must be there too.
    //
    // An in-progress composition is NEVER overwritten: the marked text belongs to the IME
    // until it commits or cancels.
    //
    // Neither is an unacknowledged human keystroke. `shouldChangeTextInRange:` has already
    // replaced the proxy text by the time the selection notification reaches this method, so
    // writing `node.value` here erases the edit that the queued delta describes: the delta
    // then carries the caret of the *pre-edit* value and a second keystroke before the next
    // projection is captured in coordinates the owner never saw (measured: owner text `abYX`
    // for `ab` + X + Y).
    //
    // The skip is scoped to the projection the edit was made against, not to the flag alone:
    // a newer projection means the owner has already judged that keystroke, so its value is
    // the truth and must reach the proxy. Skipping whenever the flag was set stranded an empty
    // proxy forever when the only fill attempt happened inside the pending window (measured:
    // hidden text storage empty right after an acknowledged insert).
    //
    // `activeTextRangeEditPending` alone is not enough: it is single-use and already consumed by
    // the time a later query path repositions the same node, so the durable companion flag below
    // carries the same version-scoped rule until the owner republishes or focus moves.
    BOOL editOutranksProjection = (self.activeTextRangeEditPending &&
            node.node.projectionVersion == self.activeTextRangeEditProjectionVersion) ||
        (self.activeLocalEditAwaitingOwner &&
            node.node.projectionVersion == self.activeLocalEditProjectionVersion);
#ifdef CJGUI_INTERNAL_TESTING
    if (getenv("PHAROS_TRACE_PROXY_SYNC")) {
        fprintf(stderr, "PHAROS_PROXY_SYNC node=%llu marked=%d pending=%d capVer=%llu nodeVer=%llu "
                "skip=%d preserve=%d awaitOwner=%d ownerLen=%lu proxyLen=%lu\n",
                (unsigned long long)node.node.nodeId, (int)self.inputProxy.hasMarkedText,
                (int)self.activeTextRangeEditPending,
                (unsigned long long)self.activeTextRangeEditProjectionVersion,
                (unsigned long long)node.node.projectionVersion, (int)editOutranksProjection,
                (int)(node.node.preservesActiveLocalText != 0),
                (int)self.activeLocalEditAwaitingOwner,
                (unsigned long)(node.value ?: @"").length, (unsigned long)self.inputProxy.string.length);
    }
#endif
    if (!self.inputProxy.hasMarkedText && !editOutranksProjection) {
        NSString *nodeValue = node.value ?: @"";
        if (![self.inputProxy.string isEqualToString:nodeValue]) {
            self.inputProxy.string = nodeValue;
            // This is also a body installation. The projection reconciliation
            // below may now see equal strings, so invalidate at the mutation
            // itself. Keep the existing selection callback/installation order.
            self.activeTextLayoutSignature = nil;
            self.activeTextBodyGeneration += 1;
            self.activeTextVisibleParagraphEnd = 0;
            if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                self.activeTextFallbackHasPendingEdit = NO;
                [self markActiveTextFallbackRunsDirtyForWholeValue];
            }
            self.activeTextLayoutNeedsVisibleGlyphs = YES;
            self.activeTextHasExactContentHeight = NO;
            self.activeTextKnownContentHeight = 0.0;
        }
        NSUInteger length = self.inputProxy.string ? self.inputProxy.string.length : 0;
        NSRange selection = self.inputProxy.selectedRange;
        if (selection.location == NSNotFound || selection.location > length) {
            self.inputProxy.selectedRange = NSMakeRange(length, 0);
        }
    }
    if (needsFontAssignment) {
        self.inputProxy.font = font;
        if (isMultiline) self.inputProxyAssignedBaseFont = font;
    }
    // Single-line hit testing, candidate/AX rectangles and the painter must
    // consume the same attributes. Multiline has its existing incremental
    // preparation below; retain the same deferred composition boundary here.
    if (!isMultiline && !self.inputProxy.hasMarkedText) {
        NSString *signature = [self activeTextAttributeSignatureForNode:node];
        if (![signature isEqualToString:self.activeTextAttributeSignature]) {
            NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
            paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
            NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{
                NSFontAttributeName: font, NSParagraphStyleAttributeName: paragraph,
                NSForegroundColorAttributeName: [NSColor colorWithSRGBRed:node.node.textRed
                    green:node.node.textGreen blue:node.node.textBlue alpha:1.0] }, node);
            self.applyingProjection = YES;
            [self applyActiveComposableTextAttributesForNode:node baseAttributes:attributes];
            self.inputProxy.typingAttributes = attributes;
            self.applyingProjection = NO;
            self.activeTextAttributeSignature = signature;
        }
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.positionProxyMicros += CjguiMonotonicMicros() - started;
    self.activeTextLayoutTrace.positionNoopWrites += sameWrites;
    self.activeTextLayoutTrace.positionChangedWrites += 9 - sameWrites;
    self.activeTextLayoutTrace.positionFirstUnlaidAfter = (uint64_t)self.inputProxy.layoutManager.firstUnlaidCharacterIndex;
    self.activeTextLayoutTrace.positionChangedMask |= changedMask;
#endif
}
- (NSRect)candidateRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    return [self candidateRectForCharacterRange:range actualRange:actualRange answered:NULL];
}

- (NSRect)candidateRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange answered:(BOOL *)answered {
    if (answered) *answered = NO;
    // The product declared a drawn caret: answer from it. This is the case a self-drawn
    // visual editor is in, where the focused node is a presentation TEXT node rather than a
    // text-input node.
    if (self.hasDeclaredInputCaret) {
        if (actualRange) *actualRange = NSMakeRange(0, 0);
        if (answered) *answered = YES;
        // `declaredInputCaretRect` is in the declaring node's own accepted-layout space, while
        // this method's contract is overlay scene space; add the node rect exactly as the
        // decoration pass does so both answers live in one coordinate system.
        NSRect declared = self.declaredInputCaretRect;
        for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
            if ((int64_t)candidate.node.nodeId != self.declaredInputCaretNodeId) continue;
            NSRect nodeRect = CjguiComposableRect(candidate, self);
            declared = NSMakeRect(NSMinX(nodeRect) + NSMinX(declared), NSMinY(nodeRect) + NSMinY(declared),
                                  MAX(NSWidth(declared), 1.5), NSHeight(declared));
            break;
        }
#ifdef CJGUI_INTERNAL_TESTING
        if (getenv("PHAROS_TRACE_CANDIDATE_RECT")) {
            fprintf(stderr, "PHAROS_CANDIDATE_RECT_DECLARED scene=%.1f,%.1f,%.1f,%.1f\n",
                    NSMinX(declared), NSMinY(declared), NSWidth(declared), NSHeight(declared));
        }
#endif
        return declared;
    }
    CJGuiInternalComposableSceneNode *node = [self activeFocusableNode];
    uint32_t kind = node ? node.node.nodeKind : 0;
    // A PRESENTATION text node is also an input target. The product renders its document body as
    // presentation TEXT nodes, and those are exactly where the user types; excluding them meant a
    // click focused only the scene overlay, so the selected input method had no NSTextInputClient
    // to compose into (measured: firstResponder=CJGuiInternalComposableSceneOverlay while real
    // Pinyin key events arrived at the process and no composition ever started).
    BOOL isTextInput = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    if (!node || !isTextInput || !self.window) {
#ifdef CJGUI_INTERNAL_TESTING
        if (getenv("PHAROS_TRACE_CANDIDATE_RECT")) {
            fprintf(stderr, "PHAROS_CANDIDATE_RECT_UNANSWERED node=%p kind=%u window=%p declaredCaret=%d\n",
                    (__bridge void *)node, kind, (__bridge void *)self.window, (int)self.hasDeclaredInputCaret);
        }
#endif
        return NSZeroRect;
    }
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    [self positionInputProxyForNode:node];
    NSLayoutManager *layoutManager = self.inputProxy.layoutManager;
    NSTextContainer *container = self.inputProxy.textContainer;
    NSString *text = self.inputProxy.string ?: @"";
    NSUInteger length = text.length;
    NSUInteger location = MIN(range.location, length);
    NSUInteger requestedEnd = MIN(NSMaxRange(range), length);
    if (actualRange) *actualRange = NSMakeRange(location, requestedEnd - location);
    if (answered) *answered = YES;
    // A rectangle query is not an input or locate intent. AppKit asks it for
    // IME candidate placement and accessibility; letting it reveal the caret
    // wrote a new multiline scroll offset while the user was only reading
    // (issue 04745be1: a coordinate query jumped the viewport). Explicit
    // focus, selection, typing and locate paths keep their own reveal calls.
    NSRect content = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    CGFloat scroll = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
        ? [self multilineScrollOffsetForNode:node] : 0.0;
    CGFloat lineHeight = CjguiComposableLineHeight(node.node.lineHeightPoints) > 0.0
        ? node.node.lineHeightPoints : MAX(1.0, [layoutManager defaultLineHeightForFont:self.inputProxy.font]);
    NSRect line = NSMakeRect(0.0, 0.0, 1.0, lineHeight);
    CGFloat caretX = 0.0;
    if (length > 0) {
        NSUInteger character = location >= length ? length - 1 : location;
        [self ensureActiveLayoutForCharacterRange:NSMakeRange(character, 1) layoutManager:layoutManager];
        if (location == length && layoutManager.extraLineFragmentTextContainer == container &&
            !NSIsEmptyRect(layoutManager.extraLineFragmentRect)) {
            line = layoutManager.extraLineFragmentRect;
            caretX = NSMinX(layoutManager.extraLineFragmentUsedRect);
        } else {
            NSUInteger glyph = [self activeGlyphIndexForCharacter:character layoutManager:layoutManager];
            line = [self activeLineFragmentForGlyph:glyph layoutManager:layoutManager];
            if (location < length) {
                caretX = [self activeGlyphLocation:glyph layoutManager:layoutManager].x;
            } else if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                caretX = CjguiMultilineTerminalInsertionX(layoutManager, length, glyph, line);
            } else {
                caretX = NSMaxX(line);
            }
        }
    }
    NSRect overlayRect = NSMakeRect(NSMinX(content) + caretX, NSMinY(content) + NSMinY(line) - scroll,
                                    1.0, MAX(1.0, NSHeight(line)));
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.candidateMicros += CjguiMonotonicMicros() - started;
#endif
    // Scene space, per the declared contract: the caller owns the conversion to screen.
    return overlayRect;
}
- (NSUInteger)characterIndexAtPoint:(NSPoint)point forNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node) return 0;
    [self positionInputProxyForNode:node];
    NSLayoutManager *layoutManager = self.inputProxy.layoutManager;
    NSTextContainer *container = self.inputProxy.textContainer;
    NSRect content = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    BOOL multiline = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    CGFloat scroll = multiline ? [self multilineScrollOffsetForNode:node] : 0.0;
    NSPoint layoutPoint = NSMakePoint(point.x - NSMinX(content), point.y - NSMinY(content) + scroll);
    [self ensureActiveLayoutForBoundingRect:NSMakeRect(0.0, MAX(0.0, layoutPoint.y - 1.0),
                                                        NSWidth(content), 2.0)
                                      container:container layoutManager:layoutManager];
    CGFloat fraction = 0.0;
    NSUInteger character = [layoutManager characterIndexForPoint:layoutPoint
                                                  inTextContainer:container
                           fractionOfDistanceBetweenInsertionPoints:&fraction];
    NSString *text = self.inputProxy.string;
    NSUInteger length = text.length;
    // TextKit can return the same terminator for the right-hand whitespace
    // of its line and for the extra, glyphless line at the end of the text.
    if (multiline && character < length && CjguiIsHardLineTerminatorBefore(text, character + 1)) {
        NSUInteger lineEnd = character;
        NSUInteger breakEnd = character + 1;
        unichar terminator = [text characterAtIndex:character];
        if (character > 0 && terminator == '\n' &&
            [text characterAtIndex:character - 1] == '\r') {
            lineEnd -= 1;
        }
        if (terminator == '\r' && breakEnd < length && [text characterAtIndex:breakEnd] == '\n') {
            breakEnd += 1;
        }
        NSRect extraLine = NSZeroRect;
        if (breakEnd == length && layoutManager.extraLineFragmentTextContainer == container) {
            extraLine = layoutManager.extraLineFragmentRect;
            if (!NSIsEmptyRect(extraLine) && layoutPoint.y >= NSMinY(extraLine)) {
                lineEnd = breakEnd;
            }
        }
        if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE")) {
            NSUInteger glyph = [self activeGlyphIndexForCharacter:character layoutManager:layoutManager];
            NSRect hitLine = [self activeLineFragmentForGlyph:glyph layoutManager:layoutManager];
            fprintf(stderr, "CJGUI_SOURCE_POINTER_LINE_END node=%llu hit16=%lu fraction=%.3f end16=%lu "
                "local=%.2f:%.2f hit_line_y=%.2f:%.2f extra_line_y=%.2f:%.2f mirror16=%lu\n",
                (unsigned long long)node.node.nodeId, (unsigned long)character, fraction,
                (unsigned long)lineEnd, layoutPoint.x, layoutPoint.y, NSMinY(hitLine), NSMaxY(hitLine),
                NSMinY(extraLine), NSMaxY(extraLine), (unsigned long)length);
        }
        return lineEnd;
    }
    if (character < length && fraction > 0.5) character += 1;
    return MIN(character, length);
}
