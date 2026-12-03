// Modifier state belongs to the pointer gesture that produced an intent, not
// to the session. An activation queued by a mouse press/complete carries the
// modifiers observed for that gesture; a keyboard or accessibility activation
// carries none, so it can never inherit the Command/Shift of an earlier mouse
// click. `session.pointerModifierFlags` is still refreshed by every pointer
// event, and only pointer-originated enqueues copy it onto their own intent.
static void CjguiStampPointerModifiersOnQueuedInteraction(CJGuiInternalSession *session,
                                                          uint32_t kind, uint32_t nodeIndex) {
    if (!session || session.destroyed) return;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    if (!last || last.kind != kind || last.recordIndex != nodeIndex) return;
    last.modifierFlags = session.pointerModifierFlags;
}

// The same rule for keyboard-produced intents: a navigation/select-all queued
// by a keyDown carries the modifiers observed on THAT key event (Shift extends
// a range, Command selects all), while a programmatic or accessibility enqueue
// keeps zero and can never inherit an earlier gesture's state.
// A mouse-down on a pointer-reporting, non-input node must carry WHERE it
// happened: the controller resolves the display offset from that point through
// the framework's hit test, so an ACTIVATE without coordinates is useless.
static void CjguiCapturePrecisePointer(CJGuiInternalQueuedInteraction *interaction,
                                       CJGuiInternalComposableSceneNode *node, NSPoint point);

static void CjguiStampPointerPositionOnQueuedInteraction(CJGuiInternalSession *session,
                                                         uint32_t kind, uint32_t nodeIndex,
                                                         NSPoint point) {
    if (!session || session.destroyed) return;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    if (!last || last.kind != kind || last.recordIndex != nodeIndex) return;
    if (nodeIndex >= session.composableNodes.count) return;
    CjguiCapturePrecisePointer(last, session.composableNodes[nodeIndex], point);
}

// Focus is enqueued before the paired selection/activation record, so stamp
// the most recent matching focus record rather than assuming it is still the
// FIFO tail. Used only by the overlay's physical mouse-down path.
static void CjguiStampPointerPositionOnRecentQueuedInteraction(CJGuiInternalSession *session,
                                                               uint32_t kind, uint32_t nodeIndex,
                                                               NSPoint point, NSUInteger firstPendingIndex) {
    if (!session || session.destroyed || nodeIndex >= session.composableNodes.count) return;
    for (NSInteger index = (NSInteger)session.pendingInteractions.count - 1;
         index >= (NSInteger)firstPendingIndex; index--) {
        CJGuiInternalQueuedInteraction *interaction = session.pendingInteractions[(NSUInteger)index];
        if (interaction.kind == kind && interaction.recordIndex == nodeIndex &&
            interaction.projectionVersion == session.composableSceneVersion) {
            CjguiCapturePrecisePointer(interaction, session.composableNodes[nodeIndex], point);
            return;
        }
    }
}

static BOOL CjguiInteractionHasOwnerReceiptPolicy(CJGuiInternalQueuedInteraction *input) {
    return input.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
        input.commandSource.isValid && input.commandSource.completionPolicy==1;
}

static BOOL CjguiIsTextHistoryShortcut(NSString *shortcut) {
    return [shortcut isEqualToString:@"shortcut:command+z"] ||
        [shortcut isEqualToString:@"shortcut:shift+command+z"];
}

static BOOL CjguiInteractionIsTextHistory(CJGuiInternalQueuedInteraction *interaction) {
    return interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
        CjguiIsTextHistoryShortcut(interaction.formText);
}

static void CjguiStampKeyboardModifiersOnQueuedInteraction(CJGuiInternalSession *session,
                                                           uint32_t kind, uint32_t nodeIndex,
                                                           NSEventModifierFlags flags) {
    if (!session || session.destroyed) return;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    if (!last || last.kind != kind || last.recordIndex != nodeIndex) return;
    last.modifierFlags = (int64_t)flags;
    // Physical caret keys and text history commands share the same owner
    // prefix. A window command without an actual text installation retains
    // its strict captured-scene route and has no text provenance.
    BOOL history = CjguiInteractionIsTextHistory(last) || CjguiInteractionHasOwnerReceiptPolicy(last);
    BOOL caret = kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
        ([last.formText isEqualToString:@"up"] || [last.formText isEqualToString:@"down"] ||
         [last.formText isEqualToString:@"left"] || [last.formText isEqualToString:@"right"] ||
         [last.formText isEqualToString:@"deleteBackward"] || [last.formText isEqualToString:@"deleteForward"] ||
         [last.formText isEqualToString:@"select_all"] ||
         CjguiIsSourcePointerSelection(last));
    if (!caret && !history) return;
    // Ordinary single-line range sessions use the existing plain-intent
    // route. They have no installed source-selection receipt from which an
    // owner caret handoff could be certified. Decide before allocating any
    // provenance: an invented caret sequence makes a legitimate delete fail
    // at the common owner handoff gate. An installed/pending source or live
    // prefix must keep its strict completion contract, even on this node kind.
    if (caret && last.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        session.ownedTextSessionEnabled &&
        last.nodeId == session.ownedTextSessionNodeId &&
        last.resourceId == session.ownedTextSessionResourceId &&
        last.nodeKind == session.ownedTextSessionNodeKind &&
        !session.installedRangeBasis && !session.installedRangeCandidate &&
        !session.installedRangeProvisional && !session.activeCaretNavigation &&
        !session.ownerSelectionHandoff.valid && !session.caretInputBranch.valid) return;
    if (history && !(session.ownerSelectionHandoff.valid && !session.ownerSelectionHandoff.completed) &&
        !CjguiInstalledRangeBasisMatchesActual(session,session.composableSceneOverlay) &&
        !session.activeCaretNavigation.caretInputBranch.valid) return;
    if (session.lastVerticalInputSequence == UINT64_MAX || !session.sessionGeneration) {
        // The key has not yet escaped the FIFO. Remove this exact tail item
        // rather than deliver an unidentifiable event after sequence exhaustion.
        [session.pendingInteractions removeLastObject];
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return;
    }
    last.inputSessionGeneration = session.sessionGeneration;
    last.inputPreviousSequence = session.lastVerticalInputSequence;
    last.inputSequence = session.lastVerticalInputSequence + 1;
    last.caretInputOriginalSceneVersion = last.projectionVersion;
    last.caretInputOriginalNodeId = last.nodeId;
    last.caretInputOriginalResourceId = last.resourceId;
    last.caretInputOriginalNodeKind = last.nodeKind;
    session.lastVerticalInputSequence = last.inputSequence;
    CjguiOwnerSelectionHandoff *ownerH=session.ownerSelectionHandoff;
    if(ownerH.valid && !ownerH.completed) {
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(session);
        const char *reason="none";
        CjguiOwnerProducerPhase phase=CjguiOwnerHandoffProducerPhase(session,ownerH,&reason);
        CjguiTraceOwnerProducerPhaseOnce(session,ownerH,phase,reason,2);
        if(!actual || phase==CjguiOwnerProducerInvalid) {
            CjguiTraceOwnerHandoffProducerIdentity(session,ownerH,actual);
            CjguiRetireOwnerHandoff(session,ownerH,"producer_binding_changed");
            [session.pendingInteractions removeObject:last];return;
        }
        last.ownerHandoff=ownerH;last.caretInputOrigin=actual;last.caretInputBranch=ownerH.branch;
        last.originalOwnerHandoffIdentity=ownerH.identity;
        ownerH.branch.lastProducedSequence=last.inputSequence;
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_INPUT id=%llu kind=caret seq=%llu previous=%llu original_A=%lld\n",
            (unsigned long long)ownerH.identity,(unsigned long long)last.inputSequence,
            (unsigned long long)last.inputPreviousSequence,(long long)actual.acceptedVersion);
    } else if (CjguiPendingOwnerCaretSource(session)) {
        // The owner already accepted the predecessor, but its target scene
        // may omit this still-installed responder while B prepares. Capture
        // this producer's actual A and keep it behind that same prefix.
        CjguiCaretInputSnapshot *a=CjguiPendingOwnerCaretSource(session);
        CjguiCaretInputBranch *branch=session.activeCaretNavigation.caretInputBranch;
        if(!branch.valid || branch!=session.caretInputBranch ||
            !CjguiFrozenCaretSourceMatchesActual(session,a)) {
            CjguiRejectCaretInputBranch(session,branch,"parked_selector_origin_changed");
            [session.pendingInteractions removeObject:last];return;
        }
        last.caretInputBranch=branch;last.caretInputOrigin=CjguiCaptureCaretInputSnapshot(session);
        branch.lastProducedSequence=last.inputSequence;
    } else if (CjguiInstalledRangeBasisMatchesActual(session,session.composableSceneOverlay)) {
        CjguiCaretInputBranch *branch=session.caretInputBranch;
        BOOL hasHeldText=NO;
        for(CJGuiInternalQueuedInteraction *item in session.pendingInteractions)
            if(item.afterCaretTextInput.branch==branch && branch) { hasHeldText=YES; break; }
        // A history command made by an already-certified original key keeps
        // that branch so its waiting raw successors can follow the receipt.
        CjguiOriginalCommandKey *original=session.interpretingOriginalCommandKey;
        BOOL interpretingOwnerEdit=original.dependency==CjguiOriginalKeyOwnerEdit &&
            session.materializingAfterCaretBranch==branch;
        BOOL interpretingPointerKey=NO;
        NSString *pointerArrow=caret && original.dependency==CjguiOriginalKeyPointerEnd ?
            CjguiPlainCaretArrowIntent(original.event) : nil;
        if(original.dependency==CjguiOriginalKeyPointerEnd &&
            (history || (pointerArrow && [last.formText isEqualToString:pointerArrow]))) {
            BOOL producedHere=last.inputProductionInvocation &&
                last.inputProductionInvocation==session.materializationInvocation &&
                last.inputProductionInvocation==session.callbackProductionInvocation;
            BOOL sameBranch=branch && original.branch==branch && session.materializingAfterCaretBranch==branch;
            BOOL currentSource=sameBranch && (!history || original.publicationB==branch.result) &&
                CjguiCompletedOriginalPointerSourceIsCurrent(session,original,original.event,
                    original.completedHandoff,branch.result);
            interpretingPointerKey=producedHere && currentSource && original.event.type==NSEventTypeKeyDown;
            if(history && getenv("CJGUI_COMMAND_ORIGIN_TRACE"))fprintf(stderr,
                "CJGUI_POINTER_HISTORY_BRANCH mono_ns=%llu key=%u event_time=%.9f scene=%llu "
                "sequence=%llu previous=%llu producer=%d same_branch=%d actual_source=%d "
                "initial_owner=%lld current_owner=%lld installation=%llu continued=%d\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),original.event.keyCode,original.event.timestamp,
                (unsigned long long)session.composableSceneVersion,(unsigned long long)last.inputSequence,
                (unsigned long long)last.inputPreviousSequence,producedHere,sameBranch,currentSource,
                (long long)branch.origin.acceptedVersion,(long long)branch.result.acceptedVersion,
                (unsigned long long)branch.result.candidate.nonce,interpretingPointerKey);
        }
        if(!branch || !branch.valid ||
            (branch.lastProducedSequence==branch.settledSequence && !hasHeldText &&
             !interpretingOwnerEdit && !interpretingPointerKey)) {
            CjguiCaretInputSnapshot *origin=CjguiCaptureCaretInputSnapshot(session);
            if(origin) {
                branch=[CjguiCaretInputBranch new];
                branch.origin=origin;branch.result=origin;branch.valid=YES;
                branch.settledSequence=last.inputPreviousSequence;
                session.caretInputBranch=branch;
            }
        }
        if(branch && branch.valid) {
            last.caretInputBranch=branch;
            last.caretInputOrigin=CjguiCaptureCaretInputSnapshot(session);
            branch.lastProducedSequence=last.inputSequence;
        }
    }
    if(CjguiInteractionHasOwnerReceiptPolicy(last))
        fprintf(stderr,"CJGUI_OWNER_COMMAND_CAPTURE mono_ns=%llu generation=%llu sequence=%llu previous=%llu scene=%llu origin_owner=%lld policy=1\n",
            (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)last.inputSessionGeneration,
            (unsigned long long)last.inputSequence,(unsigned long long)last.inputPreviousSequence,
            (unsigned long long)last.projectionVersion,(long long)last.commandSource.ownerVersion);
    if (getenv("CJGUI_CARET_FINISH_TRACE")) {
        CjguiCaretInputSnapshot *origin = last.caretInputOrigin ?: last.caretInputBranch.origin;
        fprintf(stderr, "CJGUI_CARET_INPUT_ORIGIN sequence=%llu previous=%llu intent=%s "
            "generation=%llu origin_present=%d origin_version=%lld ack_version=%lld "
            "nonce=%llu context=%llu binding=%llu scene=%llu node=%llu\n",
            (unsigned long long)last.inputSequence, (unsigned long long)last.inputPreviousSequence,
            last.formText.UTF8String ?: "", (unsigned long long)last.inputSessionGeneration,
            origin != nil, (long long)(origin ? origin.acceptedVersion : -1),
            (long long)session.installedRangeObservedAckVersion,
            (unsigned long long)origin.candidate.nonce,
            (unsigned long long)origin.candidate.contextEpoch,
            (unsigned long long)origin.candidate.bindingEpoch,
            (unsigned long long)last.projectionVersion, (unsigned long long)last.nodeId);
    }
}

// The source-input transaction still owns its externally retained slots.
static NSUInteger CjguiReservedInteractionSlots(CJGuiInternalSession *session) {
    return session.installedRangeSlotsReserved + session.rejectedAfterCaretInputs.count +
        session.exportedCaretRecoveryBytes.count +
        (session.ownerSelectionHandoff.valid && !session.ownerSelectionHandoff.completed
            ? MAX((NSUInteger)1, session.ownerSelectionHandoff.ownerReceiptDepth) : 0) +
        (session.activeCaretNavigation.ownerCommandReservedBytes ? 1 : 0);
}

static NSUInteger CjguiPendingInteractionOccupancy(CJGuiInternalSession *session) {
    return [session.pendingInteractions occupancyIncludingReservedSlots:CjguiReservedInteractionSlots(session)];
}

static BOOL CjguiEnqueueInteraction(CJGuiInternalSession *session,
    uint32_t kind, uint32_t recordIndex, NSString *formText,
    uint32_t selectionStart, uint32_t selectionEnd) {
    if (!session || session.destroyed) return NO;
    BOOL accepted = [session.pendingInteractions enqueueFormKind:kind recordIndex:recordIndex text:formText
        selectionStart:selectionStart selectionEnd:selectionEnd reservedSlots:CjguiReservedInteractionSlots(session)];
    CjguiOwnerPumpTicketNoteWork(session);
    return accepted;
}

// Diagnostic scope is synchronous on the native callback thread only.
static _Atomic uint64_t gCjguiInputTraceNext = 1;
static _Atomic uint32_t gCjguiCloseDelegateTraceRows;
static BOOL CjguiCloseLifecycleTraceEnabled(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{ const char *value = getenv("CJGUI_CLOSE_LIFECYCLE_TRACE"); enabled = value && strcmp(value, "1") == 0; });
    return enabled;
}
static void CjguiCloseDelegateTrace(const char *stage, uint64_t session) {
    if (!CjguiCloseLifecycleTraceEnabled()) return;
    if (atomic_fetch_add_explicit(&gCjguiCloseDelegateTraceRows, 1, memory_order_relaxed) >= 64) return;
    fprintf(stderr, "CJGUI_CLOSE_LIFECYCLE scope=delegate stage=%s session=%llu\n", stage, (unsigned long long)session);
}
static _Thread_local CjguiInternalInputTrace gCjguiInputTraceScope;
static _Thread_local unsigned gCjguiInputTraceDepth;
static char gCjguiInputTraceEventKey;
static BOOL CjguiInputTraceEnabled(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{ enabled = getenv("CJGUI_INPUT_LINK_TRACE") != NULL; });
    return enabled;
}
static CjguiInternalInputTrace CjguiInputTraceNew(CJGuiInternalSession *ctx, uint64_t origin) {
    CjguiInternalInputTrace t = {0};
    if (!CjguiInputTraceEnabled() || !ctx || !ctx.sessionGeneration) return t;
    uint64_t id = atomic_fetch_add(&gCjguiInputTraceNext, 1);
    if (id == 4097) fprintf(stderr, "CJGUI_INPUT_LINK stage=truncated source=raw\n");
    if (!id || id > 4096) return t;
    t.rawId = id; t.receivedNs = CjguiOwnerTraceNanoseconds(); t.origin = origin; t.sourceSession = ctx.rendererSessionToken; t.sourceGeneration = ctx.sessionGeneration;
    fprintf(stderr, "CJGUI_INPUT_LINK stage=raw session=%llu raw=%llu ns=%llu origin=%llu\n",
        (unsigned long long)t.sourceSession, (unsigned long long)t.rawId,
        (unsigned long long)t.receivedNs, (unsigned long long)t.origin);
    return t;
}
static CjguiInternalInputTrace CjguiInputTraceEvent(CJGuiInternalSession *ctx, NSEvent *event, uint64_t origin) {
    CjguiInternalInputTrace t = {0};
    if (!CjguiInputTraceEnabled() || !ctx || !event) return t;
    NSValue *saved = objc_getAssociatedObject(event, &gCjguiInputTraceEventKey);
    // A repeated delivery may be a replay; do not attribute it to the original raw event.
    if (saved) return t;
    t = CjguiInputTraceNew(ctx, origin);
    if (t.rawId) {
        CGEventRef cg = event.CGEvent;
        uint64_t userdata = cg ? (uint64_t)CGEventGetIntegerValueField(cg, kCGEventSourceUserData) : 0;
        int64_t sourcePid = cg ? CGEventGetIntegerValueField(cg, kCGEventSourceUnixProcessID) : -1;
        BOOL scrollKnown=event.type==NSEventTypeScrollWheel;
        fprintf(stderr, "CJGUI_INPUT_LINK stage=raw_detail session=%llu raw=%llu event_type=%llu key_code=%u userdata_available=%u event_userdata=%llu source_pid=%lld scroll_known=%u scroll_delta_y=%.17g line_delta_y=%.17g scroll_precise=%u\n",
            (unsigned long long)t.sourceSession, (unsigned long long)t.rawId, (unsigned long long)event.type,
            (unsigned)((event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp) ? event.keyCode : 0),
            cg ? 1u : 0u, (unsigned long long)userdata, (long long)sourcePid,scrollKnown?1u:0u,
            scrollKnown?(double)event.scrollingDeltaY:0.0,scrollKnown?(double)event.deltaY:0.0,
            scrollKnown && event.hasPreciseScrollingDeltas?1u:0u);
        CjguiOwnerTraceObserveTargetRaw(t.sourceSession, t.sourceGeneration, t.rawId, t.receivedNs,
            event.type, cg != NULL, userdata, sourcePid);
    }
    if (t.rawId) objc_setAssociatedObject(event, &gCjguiInputTraceEventKey,
        [NSValue valueWithBytes:&t objCType:@encode(CjguiInternalInputTrace)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return t;
}
static CjguiInternalInputTrace CjguiInputTraceEnter(CjguiInternalInputTrace incoming) {
    CjguiInternalInputTrace previous = gCjguiInputTraceScope;
    gCjguiInputTraceScope = gCjguiInputTraceDepth++ ? (CjguiInternalInputTrace){0} : incoming;
    return previous;
}
static void CjguiInputTraceLeave(CjguiInternalInputTrace previous) {
    if (gCjguiInputTraceDepth) --gCjguiInputTraceDepth;
    gCjguiInputTraceScope = previous;
}

static BOOL CjguiEnqueueComposableInteraction(CJGuiInternalSession *session,
                                              uint32_t kind, uint32_t nodeIndex,
                                              NSString *text, NSRange selection) {
    if (!session || session.destroyed) return NO;
    uint64_t nodeId = 0;
    int64_t resourceId = -1;
    uint32_t nodeKind = 0;
    if (kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_RESIZED) {
        if (nodeIndex >= session.composableNodes.count) return NO;
        nodeId = CjguiComposableNodeIdAtIndex(session, nodeIndex);
        resourceId = CjguiComposableNodeResourceIdAtIndex(session, nodeIndex);
        nodeKind = CjguiComposableNodeKindAtIndex(session, nodeIndex);
        if (nodeId == 0) return NO;
    }
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
        (nodeId == session.ownedTextSessionNodeId && resourceId == session.ownedTextSessionResourceId &&
         (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION))) {
        // Retire only private preparation. The original event, FIFO prefix
        // and public restore request are still consumed by their owners.
        CjguiCancelSourceProxyPreparation(session);
    }
    id productionInvocation=nil;
    CjguiOriginalCommandKey *original = session.interpretingOriginalCommandKey;
    CjguiCaretInputSnapshot *originalSource = original.branch.result;
    // AppKit emits the resulting selection synchronously from the retained
    // TEXT key, before its composition terminal is enqueued. Both observations
    // belong ahead of that key's original successors.
    BOOL pointerTextSelection = kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED &&
        nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && original.phase == 1 &&
        (original.dependency == CjguiOriginalKeyPointerMove ||
         original.dependency == CjguiOriginalKeyPointerPresentation) &&
        originalSource.nodeKind == nodeKind && originalSource.candidate.nodeId == nodeId &&
        originalSource.candidate.resourceId == resourceId;
    if(pointerTextSelection || kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
        (kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
         (session.interpretingOriginalCommandKey.dependency==CjguiOriginalKeyOwnerEdit ||
          (session.interpretingOriginalCommandKey.dependency==CjguiOriginalKeyPointerEnd &&
           session.interpretingOriginalCommandKey.completedB)) &&
         session.interpretingOriginalCommandKey.phase==1) ||
        (session.interpretingOriginalCommandKey.dependency==CjguiOriginalKeyModalExit &&
         session.interpretingOriginalCommandKey.phase==1 && session.callbackProductionInvocation &&
         session.callbackProductionInvocation==session.materializationInvocation &&
         (kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED)))
        productionInvocation=session.callbackProductionInvocation;
    CjguiInteractionIdentity identity = {nodeId, session.composableSceneVersion, resourceId, nodeKind};
    CJGuiInternalQueuedInteraction *coalesced = [session.pendingInteractions coalesceTextKind:kind
        recordIndex:nodeIndex identity:identity invocation:productionInvocation text:text selection:selection];
    if (coalesced) {
        if (CjguiInputTraceEnabled()) coalesced.inputTrace = (CjguiInternalInputTrace){0};
        CjguiOwnerPumpTicketNoteWork(session);
        return YES;
    }
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return NO;
    }
    CJGuiInternalQueuedInteraction *interaction =
        [[CJGuiInternalQueuedInteraction alloc] initWithKind:kind recordIndex:nodeIndex
                                               selectionStart:(uint32_t)MIN(selection.location, UINT32_MAX)
                                                 selectionEnd:(uint32_t)MIN(NSMaxRange(selection), UINT32_MAX)
                                                     formText:text nodeId:nodeId projectionVersion:session.composableSceneVersion
                                                   resourceId:resourceId nodeKind:nodeKind];
    if (!interaction) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return NO;
    }
    // Non-pointer enqueue: a keyboard/AX activation, focus transfer or
    // declared shortcut must not inherit an earlier mouse gesture's modifiers.
    // Pointer-originated intents are stamped by their own handler.
    interaction.modifierFlags = 0;
    interaction.physicalProducerNonce=session.physicalProducerDepth ? session.physicalProducerNonce : 0;
    if (CjguiInputTraceEnabled() && gCjguiInputTraceScope.sourceSession == session.rendererSessionToken &&
        gCjguiInputTraceScope.sourceGeneration == session.sessionGeneration)
        interaction.inputTrace = gCjguiInputTraceScope;
    // A retained ordinary insert can emit selection, whole-text and range
    // notifications. They all belong before the next original key/command;
    // none may be overtaken merely because it uses the legacy range seam.
    interaction.inputProductionInvocation=productionInvocation;
    [session.pendingInteractions addObject:interaction];
    CjguiOwnerPumpTicketNoteWork(session);
#ifdef CJGUI_INTERNAL_TESTING
    session.testComposableLastEnqueuedKind = kind;
    session.testComposableLastEnqueuedNodeId = nodeId;
    session.testComposableLastEnqueuedProjectionVersion = session.composableSceneVersion;
    session.testComposableMaxPendingInteractionCount = (uint32_t)MIN(
        UINT32_MAX, MAX((NSUInteger)session.testComposableMaxPendingInteractionCount, session.pendingInteractions.count));
#endif
    return YES;
}

static BOOL CjguiRefuseSourceSelectionInput(CJGuiInternalSession *session, NSString *intent) {
    if (!CjguiSourceInstallPending(session)) return NO;
    for (uint32_t index = 0; index < session.composableNodes.count; ++index) {
        if (CjguiComposableNodeIdAtIndex(session, index) == session.ownedTextSessionNodeId &&
            CjguiComposableNodeResourceIdAtIndex(session, index) == session.ownedTextSessionResourceId &&
            CjguiComposableNodeKindAtIndex(session, index) == session.ownedTextSessionNodeKind) {
            (void)CjguiEnqueueComposableInteraction(session,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE, index,
                [@"selection_install_pending:" stringByAppendingString:intent ?: @"text"], NSMakeRange(0, 0));
            return YES;
        }
    }
    // The new source can be absent from the old accepted scene. Refusal is
    // still an observable FIFO outcome; it cannot address or modify that scene.
    if (CjguiPendingInteractionOccupancy(session) < kCjguiPendingInteractionCapacity) {
        CJGuiInternalQueuedInteraction *notice = [[CJGuiInternalQueuedInteraction alloc]
            initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE
            recordIndex:0 selectionStart:0 selectionEnd:0
            formText:[@"selection_install_pending:" stringByAppendingString:intent ?: @"text"]
            nodeId:session.ownedTextSessionNodeId projectionVersion:session.composableSceneVersion
            resourceId:session.ownedTextSessionResourceId nodeKind:session.ownedTextSessionNodeKind];
        if (notice) {
            [session.pendingInteractions addObject:notice];
            CjguiOwnerPumpTicketNoteWork(session);
        } else {
            session.pendingInputQueueFullNotice = YES;
            CjguiOwnerPumpTicketNoteWork(session);
        }
    } else {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
    }
    return YES;
}


static void CjguiStampActualActivationPair(CJGuiInternalSession *session, NSUInteger firstIndex) {
    if (!session || session.destroyed || session.pendingInteractions.count != firstIndex + 2 ||
        session.nextActivationPairNonce == UINT64_MAX) return;
    CJGuiInternalQueuedInteraction *first = session.pendingInteractions[firstIndex];
    CJGuiInternalQueuedInteraction *second = session.pendingInteractions[firstIndex + 1];
    if (first.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
        (second.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE &&
         second.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED) ||
        first.nodeId != second.nodeId || first.resourceId != second.resourceId ||
        first.nodeKind != second.nodeKind || first.projectionVersion != second.projectionVersion) return;
    CjguiInternalActivationPrefix prefix = {
        .sessionGeneration = session.sessionGeneration, .nonce = ++session.nextActivationPairNonce,
        .sceneVersion = first.projectionVersion, .nodeId = first.nodeId, .resourceId = first.resourceId,
        .bindingEpoch = session.ownedTextSessionBindingEpoch, .nodeKind = first.nodeKind,
        .ordinal = 1, .secondKind = second.kind, .memberCount = 2, .memberKind = first.kind,
    };
    first.activationPrefix = prefix;
    prefix.ordinal = 2;
    prefix.memberKind = second.kind;
    second.activationPrefix = prefix;
}

// Preflight this callback's actual bounded tail before assigning any prefix.
static void CjguiSealPhysicalPressPrefix(CJGuiInternalSession *ctx, NSUInteger first,
    uint64_t nonce, uint64_t generation, uint64_t scene, uint64_t binding, uint64_t dequeue) {
    if (!ctx) return;
    NSUInteger count=ctx.pendingInteractions.count;
    CJGuiInternalQueuedInteraction *terminal=ctx.physicalProducerTerminal;
    if (ctx.destroyed || ctx.physicalProducerContaminated || !nonce ||
        ctx.sessionGeneration!=generation || ctx.composableSceneVersion!=scene ||
        ctx.ownedTextSessionBindingEpoch!=binding || ctx.inputDequeueSerial!=dequeue ||
        dequeue==UINT64_MAX || first>=count || count-first>kCjguiPendingInteractionCapacity ||
        !terminal || terminal!=ctx.pendingInteractions.lastObject ||
        terminal.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN) return;
    for (NSUInteger i=first; i<count; ++i) {
        CJGuiInternalQueuedInteraction *member=ctx.pendingInteractions[i];
        BOOL last=i+1==count;
        BOOL allowed=last ? member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN :
            (member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_ENTER ||
             member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_LEAVE ||
             member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
             member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL);
        if (!allowed || member.physicalProducerNonce!=nonce || member.activationPrefix.nonce ||
            member.projectionVersion!=scene || !member.nodeId ||
            (member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL && !member.bindingEpoch)) return;
    }
    for (NSUInteger i=first; i<count; ++i) {
        CJGuiInternalQueuedInteraction *member=ctx.pendingInteractions[i];
        member.activationPrefix=(CjguiInternalActivationPrefix){
            .sessionGeneration=generation,.nonce=nonce,.sceneVersion=member.projectionVersion,
            .nodeId=member.nodeId,.resourceId=member.resourceId,.bindingEpoch=binding,
            .nodeKind=member.nodeKind,.ordinal=(uint32_t)(i-first+1),
            .secondKind=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN,
            .memberCount=(uint32_t)(count-first),.memberKind=member.kind };
    }
}

static CJGuiInternalQueuedInteraction *CjguiEnqueueCompositionPhase(CJGuiInternalSession *session, uint32_t phase,
                                         uint32_t nodeIndex, NSString *text, NSRange inner,
                                         int64_t replacementStart, int64_t replacementLength,
                                         int64_t markedStart, int64_t markedLength,
                                         uint64_t compositionId, uint64_t bindingEpoch) {
    if (!session || session.destroyed) return nil;
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) {
        // A dropped terminal is never treated as delivered: the same notice the
        // ordinary path raises tells the owner the edit did not reach it.
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return nil;
    }
    CJGuiInternalQueuedInteraction *interaction =
        [[CJGuiInternalQueuedInteraction alloc] initWithKind:
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION
            recordIndex:nodeIndex
            selectionStart:(uint32_t)MIN(inner.location, UINT32_MAX)
            selectionEnd:(uint32_t)MIN(NSMaxRange(inner), UINT32_MAX)
            formText:text
            nodeId:CjguiComposableNodeIdAtIndex(session, nodeIndex)
            projectionVersion:session.composableSceneVersion
            resourceId:CjguiComposableNodeResourceIdAtIndex(session, nodeIndex)
            nodeKind:CjguiComposableNodeKindAtIndex(session, nodeIndex)];
    if (!interaction) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return nil;
    }
    interaction.modifierFlags = 0;
    interaction.compositionPhase = phase;
    interaction.replacementStart16 = replacementStart;
    interaction.replacementLength16 = replacementLength;
    interaction.markedStart16 = markedStart;
    interaction.markedLength16 = markedLength;
    interaction.compositionId = compositionId;
    interaction.bindingEpoch = bindingEpoch;
    interaction.inputProductionInvocation=session.callbackProductionInvocation;
    [session.pendingInteractions addObject:interaction];
    CjguiOwnerPumpTicketNoteWork(session);
#ifdef CJGUI_INTERNAL_TESTING
    session.testComposableLastEnqueuedKind = interaction.kind;
    session.testComposableLastEnqueuedNodeId = interaction.nodeId;
    session.testComposableLastEnqueuedProjectionVersion = session.composableSceneVersion;
    session.testComposableMaxPendingInteractionCount = (uint32_t)MIN(
        UINT32_MAX, MAX((NSUInteger)session.testComposableMaxPendingInteractionCount, session.pendingInteractions.count));
#endif
    return interaction;
}

// Bodies live after the overlay/scene-node interfaces; these forward
// declarations keep the enqueue helpers in their existing section.
static NSInteger CjguiIndexOfComposableNodeIdentity(CJGuiInternalComposableSceneOverlay *overlay,
                                                    uint64_t nodeId, int64_t resourceId,
                                                    uint32_t nodeKind);
static BOOL CjguiEmitProxyCompositionPhase(CJGuiInternalComposableInputProxy *proxy, uint32_t phase,
                                           NSString *text, NSRange inner, NSRange replacement,
                                           NSRange marked);

// The text an NSTextInputClient argument carries. The protocol declares `id`
// because an attributed string is allowed for richer input; the composition
// record always needs its plain string.
static NSString *CjguiInputArgumentText(id string) {
    if ([string isKindOfClass:[NSAttributedString class]]) return [(NSAttributedString *)string string];
    if ([string isKindOfClass:[NSString class]]) return (NSString *)string;
    return nil;
}

// AppKit resolves a not-specified replacement range BEFORE mutating: the
// current marked range while composing, otherwise the selection. Recording the
// resolution keeps the session's frozen owner range comparable with what the
// platform actually replaces.
static NSRange CjguiResolvedPlatformReplacement(NSTextView *proxy, NSRange replacementRange) {
    if (replacementRange.location != NSNotFound) return replacementRange;
    if (proxy.hasMarkedText) return proxy.markedRange;
    return proxy.selectedRange;
}

#ifdef CJGUI_INTERNAL_TESTING
static uint64_t CjguiTestUtf8ByteCount(NSString *value) {
    NSData *bytes = [(value ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    return bytes ? (uint64_t)bytes.length : 0;
}

static BOOL CjguiTestIsDataTransferKind(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_COPY ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_DROP;
}

static uint64_t CjguiTestTransferItemRetainedBytes(CJGuiInternalComposableDataTransferItem *item) {
    if (!item) return 0;
    return CjguiTestUtf8ByteCount(item.format) + CjguiTestUtf8ByteCount(item.payload) +
        item.binaryPayload.length +
        CjguiTestUtf8ByteCount(item.sourceKind) + CjguiTestUtf8ByteCount(item.sourceIdentity);
}

static uint64_t CjguiTestTransferSourcePayloadBytes(NSArray<CJGuiInternalComposableDataTransferItem *> *items) {
    uint64_t total = 0;
    for (CJGuiInternalComposableDataTransferItem *item in items) {
        if (item.item.role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE) {
            total += CjguiTestUtf8ByteCount(item.payload) + item.binaryPayload.length;
        }
    }
    return total;
}

static uint64_t CjguiTestTransferDeclarationBytes(NSArray<CJGuiInternalComposableDataTransferItem *> *items) {
    uint64_t total = 0;
    for (CJGuiInternalComposableDataTransferItem *item in items) {
        total += CjguiTestTransferItemRetainedBytes(item);
    }
    return total;
}

static uint64_t CjguiTestTransferFifoBytes(CJGuiInternalSession *session, uint32_t *outEvents) {
    uint64_t total = 0;
    uint32_t events = 0;
    if (session) {
        for (CJGuiInternalQueuedInteraction *interaction in session.pendingInteractions) {
            if (!CjguiTestIsDataTransferKind(interaction.kind)) continue;
            events += 1;
            total += CjguiTestUtf8ByteCount(interaction.formText) + interaction.dataTransferBytes.length +
                CjguiTestUtf8ByteCount(interaction.dataTransferFormat) +
                CjguiTestUtf8ByteCount(interaction.dataTransferSourceKind) +
                CjguiTestUtf8ByteCount(interaction.dataTransferSourceIdentity);
        }
    }
    if (outEvents) *outEvents = events;
    return total;
}

static void CjguiUpdateTestDataTransferRetentionPeaks(CJGuiInternalSession *session) {
    if (!session) return;
    uint64_t source = CjguiTestTransferSourcePayloadBytes(session.composableDataTransferItems);
    uint64_t accepted = CjguiTestTransferDeclarationBytes(session.composableDataTransferItems);
    uint64_t candidate = CjguiTestTransferDeclarationBytes(session.stagedComposableDataTransferItems);
    uint32_t fifoEvents = 0;
    uint64_t fifoBytes = CjguiTestTransferFifoBytes(session, &fifoEvents);
    session.testDataTransferSourcePeakBytes = MAX(session.testDataTransferSourcePeakBytes, source);
    session.testDataTransferAcceptedPeakBytes = MAX(session.testDataTransferAcceptedPeakBytes, accepted);
    session.testDataTransferCandidatePeakBytes = MAX(session.testDataTransferCandidatePeakBytes, candidate);
    session.testDataTransferFifoPeakEvents = (uint32_t)MIN(UINT32_MAX,
        MAX((NSUInteger)session.testDataTransferFifoPeakEvents, (NSUInteger)fifoEvents));
    session.testDataTransferFifoPeakBytes = MAX(session.testDataTransferFifoPeakBytes, fifoBytes);
}
#endif
