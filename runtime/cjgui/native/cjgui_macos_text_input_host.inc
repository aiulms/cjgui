// AppKit text input client for the accepted editor presentation.

@implementation CJGuiInternalComposableInputHost
- (CJGuiInternalComposableInputProxy *)inputProxyForCurrentInterpretation {
    CjguiButtonKeyInterpretation *scope=self.buttonKeyInterpretation;
    return (CJGuiInternalComposableInputProxy *)(scope ? scope.source.proxy : self.composableOverlay.inputProxy);
}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)resignFirstResponder {
    CJGuiInternalComposableSceneOverlay *o = self.composableOverlay;
    CJGuiInternalSession *ctx = o.session;
    const char *configured = getenv("CJGUI_COMMAND_CONTEXT_TRACE_TARGET");
    if (configured && ctx.commandTraceResponderLossCount < 8 && ctx.installedRangeBasis.active &&
        CjguiInputProxyIsFirstResponder(o)) {
        ctx.commandTraceResponderLossCount++;
        NSEvent *event = NSApp.currentEvent;
        NSPoint point = [o convertPoint:event.locationInWindow fromView:nil];
        CJGuiInternalComposableSceneNode *hit = event.window == ctx.window ? [o nodeAtPoint:point] : nil;
        fprintf(stderr, "CJGUI_COMMAND_FIRST_RESPONDER_LOSS sample=%u event=%lu same_window=%d hit=%llu active=%llu command_valid=%d basis_nonce=%llu\n",
            ctx.commandTraceResponderLossCount, (unsigned long)event.type, event.window == ctx.window,
            (unsigned long long)hit.node.nodeId, (unsigned long long)o.activeNodeId,
            ctx.commandTextContext.valid, (unsigned long long)ctx.installedRangeBasis.candidate.nonce);
        NSArray<NSString *> *stack = NSThread.callStackSymbols;
        for (NSUInteger i = 0; i < MIN((NSUInteger)10, stack.count); i++)
            fprintf(stderr, "CJGUI_COMMAND_FIRST_RESPONDER_STACK %s\n", stack[i].UTF8String);
    }
    BOOL resigned = [super resignFirstResponder];
    if (resigned) {
        CjguiDetachDeferredTextDraft(ctx);
        [o dismissDetachedSourceReading];
    }
    return resigned;
}
- (BOOL)isAccessibilityElement { return NO; }
// The hidden NSTextInputClient is the actual first responder. App-level AX
// focus ascends through ignored views, so its accessible parent must be the
// current semantic input owner, rather than falling through to AXWindow.
// The overlay's focus predicate checks this exact host and accepted binding.
- (id)accessibilityParent {
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    if (overlay && CjguiInputProxyIsFirstResponder(overlay)) {
        id focused = [overlay accessibilityFocusedUIElement];
        if (focused && focused != overlay) return focused;
    }
    return [super accessibilityParent];
}
- (NSTextInputContext *)inputContext {
    if (!_ownedInputContext) _ownedInputContext = [[NSTextInputContext alloc] initWithClient:self];
    return _ownedInputContext;
}
- (void)keyDown:(NSEvent *)event {
    // The host is the actual first responder; overlay-only traces miss keys
    // interpreted by the parked adapter's text input context.
    if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
        static _Atomic(uint64_t) gHostKeySequence = 0;
        uint64_t sequence = atomic_fetch_add_explicit(&gHostKeySequence, 1, memory_order_relaxed) + 1;
        if (sequence <= 512) {
            CJGuiInternalComposableSceneOverlay *o = self.composableOverlay;
            fprintf(stderr, "CJGUI_KEY_HOST seq=%llu mono_ns=%llu event_time=%.9f keyCode=%u first_responder=%d parked=%d pending_caret=%d source_install=%d marked=%d node=%llu scene=%llu\n",
                (unsigned long long)sequence, (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
                event.timestamp, (unsigned)event.keyCode, (int)(self.window.firstResponder == self),
                (int)o.sourceInputParked, (int)(CjguiPendingOwnerCaretSource(o.session) != nil),
                (int)CjguiSourceInstallPending(o.session), (int)o.inputProxy.hasMarkedText,
                (unsigned long long)o.activeNodeId, (unsigned long long)o.session.composableSceneVersion);
        }
    }
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    if ([overlay routePendingSourceTab:event fromResponder:self]) return;
    CjguiDeferredTextDraft *draft = CjguiCurrentDeferredTextDraft(overlay);
    if (draft && !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) &&
        (draft.editor.hasMarkedText || CjguiEventCanProduceOrdinaryTextRange(event))) {
        [self.inputContext handleEvent:event];
        return;
    }
    [overlay.inputProxy keyDown:event];
}
- (void)insertText:(id)text replacementRange:(NSRange)range {
    CjguiDeferredTextDraft *draft = CjguiCurrentDeferredTextDraft(self.composableOverlay);
    if (draft && !self.buttonKeyInterpretation) {
        if (CjguiDeferredDraftAccepts(draft, text, range)) [draft.editor insertText:text replacementRange:range];
        CjguiOwnerPumpTicketNoteWork(self.composableOverlay.session);
        return;
    }
    CjguiWithInputProduction(self.composableOverlay.session, ^{ [[self inputProxyForCurrentInterpretation] insertText:text replacementRange:range]; });
}
- (void)setMarkedText:(id)text selectedRange:(NSRange)selection replacementRange:(NSRange)range {
    CjguiDeferredTextDraft *draft = CjguiCurrentDeferredTextDraft(self.composableOverlay);
    if (draft && !self.buttonKeyInterpretation) {
        if (CjguiDeferredDraftAccepts(draft, text, range))
            [draft.editor setMarkedText:text selectedRange:selection replacementRange:range];
        CjguiOwnerPumpTicketNoteWork(self.composableOverlay.session);
        return;
    }
    CjguiWithInputProduction(self.composableOverlay.session, ^{ [[self inputProxyForCurrentInterpretation] setMarkedText:text selectedRange:selection replacementRange:range]; });
}
- (NSTextView *)draftOrProxyForCurrentInterpretation {
    CjguiDeferredTextDraft *draft = self.buttonKeyInterpretation ? nil : CjguiCurrentDeferredTextDraft(self.composableOverlay);
    return draft.editor ?: [self inputProxyForCurrentInterpretation];
}
- (void)unmarkText {
    CjguiDeferredTextDraft *draft = self.buttonKeyInterpretation ? nil : CjguiCurrentDeferredTextDraft(self.composableOverlay);
    if (draft) {
        [draft.editor unmarkText];
        CjguiOwnerPumpTicketNoteWork(self.composableOverlay.session);
    } else {
        CjguiWithInputProduction(self.composableOverlay.session, ^{ [[self inputProxyForCurrentInterpretation] unmarkText]; });
    }
}
- (BOOL)hasMarkedText { return [self draftOrProxyForCurrentInterpretation].hasMarkedText; }
- (NSRange)markedRange { return [self draftOrProxyForCurrentInterpretation].markedRange; }
- (NSRange)selectedRange { return [self draftOrProxyForCurrentInterpretation].selectedRange; }
- (NSArray<NSAttributedStringKey> *)validAttributesForMarkedText {
    return [self inputProxyForCurrentInterpretation].validAttributesForMarkedText;
}
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual {
    return [[self draftOrProxyForCurrentInterpretation] attributedSubstringForProposedRange:range actualRange:actual];
}
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual {
    if (!self.buttonKeyInterpretation && CjguiCurrentDeferredTextDraft(self.composableOverlay)) {
        if (actual) *actual = range;
        return [self.composableOverlay.inputProxy firstRectForCharacterRange:self.composableOverlay.inputProxy.selectedRange
            actualRange:NULL];
    }
    return [[self inputProxyForCurrentInterpretation] firstRectForCharacterRange:range actualRange:actual];
}
- (NSUInteger)characterIndexForPoint:(NSPoint)point {
    return [[self inputProxyForCurrentInterpretation] characterIndexForPoint:point];
}
- (void)doCommandBySelector:(SEL)selector {
    CjguiButtonKeyInterpretation *scope=self.buttonKeyInterpretation;
    if(scope && !CjguiButtonKeySourceIsCurrent(scope.session,scope)) {
        fprintf(stderr,"CJGUI_BUTTON_KEY_COMMAND_NOT_ADMITTED reason=source_invalidated wrote_proxy=false\n");
        return;
    }
    CjguiDeferredTextDraft *draft = scope ? nil : CjguiCurrentDeferredTextDraft(self.composableOverlay);
    if (draft && (selector == @selector(deleteBackward:) || selector == @selector(deleteForward:) ||
        selector == @selector(insertNewline:))) {
        if (selector != @selector(insertNewline:) || CjguiDeferredDraftAccepts(draft, @"\n", NSMakeRange(NSNotFound, 0)))
            [draft.editor doCommandBySelector:selector];
        CjguiOwnerPumpTicketNoteWork(self.composableOverlay.session);
        return;
    }
    CjguiWithInputProduction(self.composableOverlay.session, ^{ [[self inputProxyForCurrentInterpretation] doCommandBySelector:selector]; });
}
- (void)selectAll:(id)sender {
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    NSUInteger queueBefore = CjguiSelectAllTraceEnabled() ? overlay.session.pendingInteractions.count : 0;
    CjguiTraceSelectAllDecision("host", overlay, "forward_proxy", nil, NO, NO,
                                queueBefore);
    [overlay.inputProxy selectAll:sender];
}
- (void)copy:(id)sender { [self.composableOverlay.inputProxy copy:sender]; }
- (void)cut:(id)sender { [self.composableOverlay.inputProxy cut:sender]; }
- (void)paste:(id)sender { [self.composableOverlay.inputProxy paste:sender]; }
- (void)undo:(id)sender { [self.composableOverlay.inputProxy doCommandBySelector:@selector(undo:)]; }
- (void)redo:(id)sender { [self.composableOverlay.inputProxy doCommandBySelector:@selector(redo:)]; }
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
    return [self.composableOverlay.inputProxy validateUserInterfaceItem:item];
}
- (BOOL)readSelectionFromPasteboard:(NSPasteboard *)pasteboard {
    return [self.composableOverlay.inputProxy readSelectionFromPasteboard:pasteboard];
}
- (BOOL)writeSelectionToPasteboard:(NSPasteboard *)pasteboard types:(NSArray<NSPasteboardType> *)types {
    return [self.composableOverlay.inputProxy writeSelectionToPasteboard:pasteboard types:types];
}
@end
