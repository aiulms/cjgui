
static CjguiInternalRendererStatus CjguiRestoreComposableSelection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, BOOL revealCaret,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd || !expectedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        uint64_t dispatchStarted = cjgui_internal_renderer_owner_trace_ns();
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_RESTORE_SELECTION, ^{
            uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
            status = CjguiRestoreComposableSelectionOnMain(session, nodeId, resourceId, nodeKind,
                sceneVersion, expectedValue, selectionStart, selectionEnd, revealCaret, outSelectionStart, outSelectionEnd);
            CjguiTraceOwnerPhase(session, "restore_composable_selection.main", mainStarted);
        });
        CjguiTraceOwnerPhase(session, "restore_composable_selection.dispatch_sync", dispatchStarted);
        return status;
    }
    uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
    CjguiInternalRendererStatus status = CjguiRestoreComposableSelectionOnMain(session, nodeId, resourceId,
        nodeKind, sceneVersion, expectedValue, selectionStart, selectionEnd,
        revealCaret, outSelectionStart, outSelectionEnd);
    CjguiTraceOwnerPhase(session, "restore_composable_selection.main", mainStarted);
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_selection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    return CjguiRestoreComposableSelection(session, nodeId, resourceId, nodeKind, sceneVersion,
        expectedValue, selectionStart, selectionEnd, YES, outSelectionStart, outSelectionEnd);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_page_selection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    return CjguiRestoreComposableSelection(session, nodeId, resourceId, nodeKind, sceneVersion,
        expectedValue, selectionStart, selectionEnd, NO, outSelectionStart, outSelectionEnd);
}

// REANCHOR: see the header. Two mechanisms are attempted in order: (1) keep the
// live marked run and rewrite only the surrounding storage (the input source
// never sees its conversion interrupted), (2) if the storage edits dropped the
// marked state, re-install the same preedit through the ordinary client entry.
// The readback at the end decides: anything that does not match the assembled
// target leaves the caller to cancel instead of continuing on a broken proxy.
//
// `replacementStart16 == UINT32_MAX` infers the range from the proxy itself: the
// marked run keeps its absolute offset, so the text before it (the old head)
// must survive verbatim at the front of `base`; the preedit is then installed at
// that same offset and everything after it is whatever the new base carries
// there. A change inside the head (or a shortened head) is refused, never
// guessed.
static CjguiInternalRendererStatus
CjguiInstallCompositionReanchor(CJGuiInternalComposableSceneOverlay *overlay,
                                CJGuiInternalComposableInputProxy *proxy, NSString *base,
                                uint32_t replacementStart16, uint32_t replacementLength16,
                                uint32_t *outMechanism, NSRange *outMarked, NSRange *outInner) {
    if (!outMechanism || !outMarked || !outInner || !base) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=bad_arguments\n");
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outMechanism = 0;
    *outMarked = NSMakeRange(0, 0);
    *outInner = NSMakeRange(0, 0);
    if (!proxy || !proxy.hasMarkedText || !proxy.compositionSessionOwned) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=no_live_composition proxy=%d marked=%d owned=%d\n",
            (int)(proxy != nil), proxy ? (int)proxy.hasMarkedText : 0,
            proxy ? (int)proxy.compositionSessionOwned : 0);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *old = proxy.string ?: @"";
    NSRange marked = proxy.markedRange;
    if (marked.location == NSNotFound || NSMaxRange(marked) > old.length) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=marked_range_invalid loc=%ld len=%lu oldLen=%lu\n",
            (long)marked.location, (unsigned long)marked.length, (unsigned long)old.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *preedit = [old substringWithRange:marked];
    NSRange inner = proxy.selectedRange;
    if (inner.location < marked.location || NSMaxRange(inner) > NSMaxRange(marked)) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=inner_outside_marked inner=%lu+%lu marked=%lu+%lu\n",
            (unsigned long)inner.location, (unsigned long)inner.length,
            (unsigned long)marked.location, (unsigned long)marked.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSUInteger innerAnchor = inner.location - marked.location;
    NSUInteger innerFocus = NSMaxRange(inner) - marked.location;
    // UINT32_MAX-1: infer the range AND leave the client unmarked (no re-install).
    // The experiment this serves: does the input source itself survive the storage
    // update, or is the conversion buffer already gone?
    BOOL allowReinstall = YES;
    if (replacementStart16 == UINT32_MAX - 1) {
        allowReinstall = NO;
        replacementStart16 = UINT32_MAX;
    }
    if (replacementStart16 == UINT32_MAX) {
        NSString *head = [old substringToIndex:marked.location];
        // `hasPrefix:@""` answers NO on this Foundation, and an empty head is the
        // ordinary "composition at offset 0" case, so test the length explicitly.
        if (head.length > 0 && ![base hasPrefix:head]) {
            fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=head_changed marked=%lu+%lu baseLen=%lu oldLen=%lu "
                    "base=[%s] old=[%s]\n",
                (unsigned long)marked.location, (unsigned long)marked.length,
                (unsigned long)base.length, (unsigned long)old.length,
                [[base substringToIndex:MIN(base.length, (NSUInteger)48)] UTF8String],
                [[old substringToIndex:MIN(old.length, (NSUInteger)48)] UTF8String]);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        replacementStart16 = (uint32_t)head.length;
        replacementLength16 = 0;
    }
    if ((NSUInteger)replacementStart16 > base.length ||
        (NSUInteger)replacementLength16 > base.length - (NSUInteger)replacementStart16) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=range_outside_base start=%u len=%u baseLen=%lu\n",
            replacementStart16, replacementLength16, (unsigned long)base.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *newPrefix = [base substringToIndex:(NSUInteger)replacementStart16];
    NSString *newSuffix = [base substringFromIndex:(NSUInteger)replacementStart16 + (NSUInteger)replacementLength16];
    NSString *target = [NSString stringWithFormat:@"%@%@%@", newPrefix, preedit, newSuffix];
    NSUInteger expectedMarkedStart = newPrefix.length;
    uint32_t mechanism = 1;
    BOOL targetAlreadyInstalled = [old isEqualToString:target] && marked.location == expectedMarkedStart &&
        marked.length == preedit.length;
    if (!targetAlreadyInstalled) {
        // Mechanism 1: edit only the storage outside the marked run. Tail first, then
        // head; with the marked run untouched the platform composition keeps its
        // segment and attributes. The edits go through shouldChangeTextInRange:/
        // didChangeText so the text view adjusts its own ranges (including the
        // marked run) instead of seeing a raw storage mutation and dropping it.
        overlay.applyingProjection = YES;
        overlay.compositionTerminalInFlight = YES;
        NSTextStorage *storage = proxy.textStorage;
        NSRange tailRange = NSMakeRange(NSMaxRange(marked), old.length - NSMaxRange(marked));
        if ([proxy shouldChangeTextInRange:tailRange replacementString:newSuffix]) {
            [storage replaceCharactersInRange:tailRange withString:newSuffix];
            [proxy didChangeText];
        }
        NSRange headRange = NSMakeRange(0, marked.location);
        if ([proxy shouldChangeTextInRange:headRange replacementString:newPrefix]) {
            [storage replaceCharactersInRange:headRange withString:newPrefix];
            [proxy didChangeText];
        }
        overlay.compositionTerminalInFlight = NO;
        overlay.applyingProjection = NO;
        if (!allowReinstall) {
            mechanism = 3;
        } else if (!proxy.hasMarkedText) {
            // Mechanism 2: the storage edits ended the marked state. Re-install the
            // same preedit through the ordinary client entry, on the same node. The
            // replacement range must describe where the preedit lives NOW: the
            // storage edit already put it in place, so it replaces the run the old
            // preedit occupied instead of inserting a second copy.
            NSString *current = proxy.string ?: @"";
            NSUInteger replaceLength = 0;
            if ([current isEqualToString:target]) {
                replaceLength = preedit.length;
            } else if (![current isEqualToString:base]) {
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            mechanism = 2;
            overlay.applyingProjection = YES;
            overlay.compositionTerminalInFlight = YES;
            [(NSTextView *)proxy setMarkedText:preedit
                                 selectedRange:NSMakeRange(innerAnchor, innerFocus - innerAnchor)
                              replacementRange:NSMakeRange(expectedMarkedStart, replaceLength)];
            overlay.compositionTerminalInFlight = NO;
            overlay.applyingProjection = NO;
        }
    }
    // Read back what the proxy actually holds before reporting success.
    NSString *readBack = proxy.string ?: @"";
    NSRange readMarked = proxy.markedRange;
    if (mechanism == 3) {
        // The client is intentionally left unmarked: only the text has to be right.
        if (![readBack isEqualToString:target]) {
            fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=readback_mismatch_unmarked readLen=%lu targetLen=%lu\n",
                (unsigned long)readBack.length, (unsigned long)target.length);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        proxy.compositionBaseString = base;
        proxy.compositionBaseSelection = NSMakeRange((NSUInteger)replacementStart16, 0);
        if ([proxy respondsToSelector:@selector(inputContext)]) {
            [(NSTextInputContext *)[proxy inputContext] invalidateCharacterCoordinates];
        }
        // The unmarked route has no marked run to read back; the preedit sits in the
        // storage as ordinary text. Print it so the discriminant record shows which
        // mechanism actually ran.
        fprintf(stderr, "CJGUI_REANCHOR_INSTALL mechanism=%u marked=0+0 inner=0+0 baseLen=%lu "
                "unmarked_preedit=%lu\n",
            mechanism, (unsigned long)base.length, (unsigned long)preedit.length);
        *outMechanism = mechanism;
        *outMarked = NSMakeRange(expectedMarkedStart, preedit.length);
        *outInner = NSMakeRange(expectedMarkedStart + innerAnchor, innerFocus - innerAnchor);
        overlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
        overlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
        [overlay refreshGpuTextForActiveInput];
        [overlay setNeedsDisplay:YES];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (![readBack isEqualToString:target] || !proxy.hasMarkedText ||
        readMarked.location == NSNotFound || readMarked.location != expectedMarkedStart ||
        readMarked.length != preedit.length) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=readback_mismatch mechanism=%u marked=%ld+%lu "
                "expected=%lu+%lu readLen=%lu targetLen=%lu\n",
            mechanism, (long)readMarked.location, (unsigned long)readMarked.length,
            (unsigned long)expectedMarkedStart, (unsigned long)preedit.length,
            (unsigned long)readBack.length, (unsigned long)target.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    // The cancel base must roll back to the NEW projection, not the pre-write one.
    proxy.compositionBaseString = base;
    proxy.compositionBaseSelection = NSMakeRange((NSUInteger)replacementStart16, 0);
    NSRange applied = NSMakeRange(readMarked.location + innerAnchor, innerFocus - innerAnchor);
    overlay.applyingProjection = YES;
    proxy.selectedRange = applied;
    overlay.applyingProjection = NO;
    NSRange readSel = proxy.selectedRange;
    if (readSel.location < readMarked.location || NSMaxRange(readSel) > NSMaxRange(readMarked)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if ([proxy respondsToSelector:@selector(inputContext)]) {
        [(NSTextInputContext *)[proxy inputContext] invalidateCharacterCoordinates];
    }
    *outMechanism = mechanism;
    *outMarked = readMarked;
    *outInner = readSel;
    fprintf(stderr, "CJGUI_REANCHOR_INSTALL mechanism=%u marked=%lu+%lu inner=%lu+%lu baseLen=%lu\n",
        mechanism, (unsigned long)readMarked.location, (unsigned long)readMarked.length,
        (unsigned long)readSel.location, (unsigned long)(NSMaxRange(readSel) - readSel.location),
        (unsigned long)base.length);
    overlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
    overlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
    [overlay refreshGpuTextForActiveInput];
    [overlay setNeedsDisplay:YES];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_reanchor_composition(uint64_t session, uint64_t nodeId,
                                             int64_t resourceId, uint32_t nodeKind,
                                             uint64_t sceneVersion, const char *newBaseText,
                                             uint32_t replacementStart16, uint32_t replacementLength16,
                                             uint32_t *outMechanism,
                                             uint32_t *outMarkedStart16, uint32_t *outMarkedLength16,
                                             uint32_t *outInnerStart16, uint32_t *outInnerEnd16) {
    if (!outMechanism || !outMarkedStart16 || !outMarkedLength16 || !outInnerStart16 ||
        !outInnerEnd16 || !newBaseText) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outMechanism = 0;
    *outMarkedStart16 = 0; *outMarkedLength16 = 0; *outInnerStart16 = 0; *outInnerEnd16 = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_reanchor_composition(session, nodeId, resourceId, nodeKind,
                sceneVersion, newBaseText, replacementStart16, replacementLength16, outMechanism,
                outMarkedStart16, outMarkedLength16, outInnerStart16, outInnerEnd16);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.composableSceneVersion != sceneVersion) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableInputProxy *proxy = (CJGuiInternalComposableInputProxy *)overlay.inputProxy;
    if (!proxy || !proxy.hasMarkedText || !proxy.compositionSessionOwned ||
        !CjguiInputProxyIsFirstResponder(overlay)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (proxy.compositionSessionNodeId != nodeId || proxy.compositionSessionResourceId != resourceId ||
        proxy.compositionSessionNodeKind != nodeKind) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *base = [NSString stringWithUTF8String:newBaseText];
    if (!base) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint32_t mechanism = 0;
    NSRange readMarked = NSMakeRange(0, 0);
    NSRange readSel = NSMakeRange(0, 0);
    CjguiInternalRendererStatus installed = CjguiInstallCompositionReanchor(overlay, proxy, base,
        replacementStart16, replacementLength16, &mechanism, &readMarked, &readSel);
    if (installed != CJGUI_INTERNAL_RENDERER_OK) {
        return installed;
    }
    *outMechanism = mechanism;
    *outMarkedStart16 = (uint32_t)readMarked.location;
    *outMarkedLength16 = (uint32_t)readMarked.length;
    *outInnerStart16 = (uint32_t)readSel.location;
    *outInnerEnd16 = (uint32_t)NSMaxRange(readSel);
    return CJGUI_INTERNAL_RENDERER_OK;
}

// REANCHOR: arm one request for the NEXT accepted scene of this exact node. The
// window calls this before publishing a candidate whose owner value advanced
// during an arbitrated composition; the accept path then preserves the live
// marked run instead of cancelling it. `baseText == NULL` clears the request.
// Arming changes no proxy state and no owner state.
CjguiInternalRendererStatus
cjgui_internal_renderer_arm_composition_reanchor(uint64_t session, uint64_t nodeId,
                                                 int64_t resourceId, uint32_t nodeKind,
                                                 const char *baseText,
                                                 uint32_t replacementStart16,
                                                 uint32_t replacementLength16) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_arm_composition_reanchor(session, nodeId, resourceId,
                nodeKind, baseText, replacementStart16, replacementLength16);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!baseText) {
        overlay.armedReanchorBase = nil;
        overlay.armedReanchorActive = NO;
        overlay.armedReanchorNodeId = 0;
        overlay.armedReanchorResourceId = -1;
        overlay.armedReanchorNodeKind = 0;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    NSString *base = [NSString stringWithUTF8String:baseText];
    if (!base) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    overlay.armedReanchorNodeId = nodeId;
    overlay.armedReanchorResourceId = resourceId;
    overlay.armedReanchorNodeKind = nodeKind;
    overlay.armedReanchorStart16 = replacementStart16;
    overlay.armedReanchorLength16 = replacementLength16;
    overlay.armedReanchorBase = base;
    overlay.armedReanchorActive = YES;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_read_composable_selection(uint64_t session, uint64_t nodeId,
                                                  int64_t resourceId, uint32_t nodeKind,
                                                  uint64_t sceneVersion, const char *expectedValue,
                                                  uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd || !expectedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_READ_SELECTION, ^{
            status = cjgui_internal_renderer_read_composable_selection(session, nodeId, resourceId, nodeKind,
                sceneVersion, expectedValue, outSelectionStart, outSelectionEnd);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.composableSceneVersion != sceneVersion) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *expected = [NSString stringWithUTF8String:expectedValue];
    if (!expected || !CjguiInputProxyIsFirstResponder(overlay) || overlay.inputProxy.hasMarkedText) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId || node.node.resourceId != resourceId ||
            node.node.nodeKind != nodeKind || node.node.isInteractive == 0 ||
            overlay.activeNodeId != nodeId || overlay.activeNodeIndex != node.index ||
            overlay.activeNodeResourceId != resourceId || overlay.activeNodeKind != nodeKind ||
            overlay.activeProjectionVersion != node.node.projectionVersion) continue;
        if (![node.value isEqualToString:expected] || ![overlay.inputProxy.string isEqualToString:expected]) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        NSRange selected = overlay.inputProxy.selectedRange;
        if (selected.location > UINT32_MAX || NSMaxRange(selected) > UINT32_MAX) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        *outSelectionStart = (uint32_t)selected.location;
        *outSelectionEnd = (uint32_t)NSMaxRange(selected);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}


// Roll back the hidden text proxy after the application REFUSED a range edit.
//
// A refused edit leaves the platform proxy holding local text the owner never
// accepted. The ordinary projection path cannot repair it: the Cangjie scene is
// unchanged (so the semantic fast path and per-node reuse skip staging), and the
// native value check treats "candidate == previous value" plus "proxy != previous
// value" as a local edit that must be preserved. This entry repairs exactly that
// transient state:
//   - the target must still be the ACTIVE node with the same identity and
//     projection version,
//   - the accepted value must still be the value the committed node carries,
//   - no composition may be in flight.
// It installs the accepted text under projection suppression (so no synthetic
// human edit event is produced), installs a grapheme-safe collapsed caret, and
// invalidates the derived text resources, accessibility value and paint. It
// never invents document truth: it only restores what the owner already
// accepted. Returns the installed UTF-16 selection through the out parameters.
CjguiInternalRendererStatus
cjgui_internal_renderer_recover_active_text_proxy(uint64_t session, uint64_t nodeId,
                                                  int64_t resourceId, uint32_t nodeKind,
                                                  const char *acceptedValue,
                                                  uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd || !acceptedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_RECOVER_TEXT_PROXY, ^{
            status = cjgui_internal_renderer_recover_active_text_proxy(session, nodeId, resourceId, nodeKind,
                acceptedValue, outSelectionStart, outSelectionEnd);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
        nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *accepted = [NSString stringWithUTF8String:acceptedValue];
    if (!accepted) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // Never clobber an in-flight composition, and never repair an unfocused
    // node: the intent only ever describes the active speculative edit.
    if (overlay.inputProxy.hasMarkedText || !CjguiInputProxyIsFirstResponder(overlay)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId || node.node.resourceId != resourceId ||
            node.node.nodeKind != nodeKind || node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
            overlay.activeNodeId != nodeId || overlay.activeNodeIndex != node.index ||
            overlay.activeNodeResourceId != resourceId || overlay.activeNodeKind != nodeKind ||
            overlay.activeProjectionVersion != node.node.projectionVersion) continue;
        // The committed node is the accepted truth; anything else means the
        // scene moved on and the caller must use the normal projection path.
        if (![node.value isEqualToString:accepted]) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        NSRange applied = CjguiComposedSelection(accepted, accepted.length, accepted.length);
        overlay.applyingProjection = YES;
        overlay.inputProxy.string = accepted;
        overlay.inputProxy.selectedRange = applied;
        overlay.applyingProjection = NO;
        overlay.activeTextFallbackHasPendingEdit = NO;
        overlay.activeTextRangeEditPending = NO;
        // The accepted value is installed below, so nothing is awaiting the owner any more.
        overlay.activeLocalEditAwaitingOwner = NO;
        overlay.activeLocalEditProjectionVersion = 0;
        overlay.activeTextLayoutNeedsVisibleGlyphs = YES;
        overlay.activeTextHasExactContentHeight = NO;
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            [overlay markActiveTextFallbackRunsDirtyForWholeValue];
        }
        applied = overlay.inputProxy.selectedRange;
        if (applied.location > UINT32_MAX || NSMaxRange(applied) > UINT32_MAX) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        *outSelectionStart = (uint32_t)applied.location;
        *outSelectionEnd = (uint32_t)NSMaxRange(applied);
        [overlay postAccessibilityValueChangedForNode:node];
        [overlay postAccessibilitySelectionChangedForNode:node];
        [overlay refreshGpuTextForActiveInput];
        [overlay setNeedsDisplay:YES];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_cancel_composable_pointer_capture(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    [ctx.composableSceneOverlay cancelPointerCapture];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(uint64_t session,
                                                                 uint64_t gestureEpoch) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(session, gestureEpoch);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (gestureEpoch != 0 && overlay.pointerCaptureActive &&
        overlay.pointerCaptureGestureEpoch == gestureEpoch) [overlay cancelPointerCapture];
    // The owner may refuse this gesture before or after the platform mouse-up.
    // No later END can prove its selection. Retire only its unfinished custody;
    // leave a completed gesture and any successor alone.
    CjguiPointerTerminalCustody *terminal = ctx.pointerTerminalCustody;
    if (gestureEpoch != 0 && terminal && !terminal.completed && terminal.window == ctx.window &&
        terminal.generation == ctx.sessionGeneration &&
        terminal.originalBegin.pointerStreamBindingEpoch == gestureEpoch) {
        terminal.refusalReason = @"owner_pointer_capture_cancelled";
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input = queued.originalCommandKey;
            if (input.pointerTerminal == terminal && input.phase == 0 && !input.refusalReason &&
                !(input.dependency==CjguiOriginalKeyPointerPresentation && input.presentationEpisode &&
                  input.presentationEpisode.pointer==terminal &&
                  input.presentationPredecessor==input.presentationEpisode.presentationTerminal))
                input.refusalReason = terminal.refusalReason;
        }
        CjguiRetirePointerTerminalCharge(ctx, terminal);
        ctx.pointerTerminalCustody = nil;
        CjguiOwnerPumpTicketNoteWork(ctx);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture_gesture_key(
    uint64_t session, uint64_t appInstance, uint64_t componentInstance,
    uint64_t surfaceGeneration, int64_t pointerId, uint64_t gestureEpoch) {
    (void)session; (void)appInstance; (void)componentInstance;
    (void)surfaceGeneration; (void)pointerId; (void)gestureEpoch;
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

