// A presentation commit holds original keys until its own selection is installed.
static BOOL CjguiDirectPresentationCanHoldOriginal(CJGuiInternalSession *ctx,
    CjguiPointerPresentationEpisode *episode) {
    CjguiCaretInputSnapshot *before=episode.directSource.selection;
    if(!before || episode.presentationReady)return YES;
    if(!CjguiInstalledRangeBasisIdentityMatchesActual(ctx,ctx.composableSceneOverlay))return NO;
    CjguiInternalInstalledRangeCandidate actual=ctx.installedRangeBasis.candidate;
    if(actual.windowInstanceToken!=before.candidate.windowInstanceToken ||
        actual.contextEpoch!=before.candidate.contextEpoch)return NO;
    if(actual.bindingEpoch==before.candidate.bindingEpoch && actual.nonce==before.candidate.nonce)return YES;
    // The old binding can change during the exact installation. Its new basis
    // may hold a key for completion, but does not authorize interpretation.
    return episode.presentationAccepted && actual.nonce==ctx.selectionReceiptTransferId &&
        actual.ownerVersion==episode.presentationVersion && actual.mirrorRevision==(uint64_t)episode.presentationMirror;
}

static int CjguiRetainPointerPresentationKey(CJGuiInternalSession *ctx,NSEvent *event,
    CjguiOriginalCommandKey *first) {
    CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
    CjguiPointerTerminalCustody *t=episode.pointer;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    if(!episode.presentationTerminal || episode.presentationRefused ||
        !CjguiPresentationEpisodeClientIsCurrent(ctx,episode) || o.compositionTerminalInFlight ||
        NSApp.keyWindow!=ctx.window || !CjguiDirectPresentationCanHoldOriginal(ctx,episode))return 0;
    if(episode.presentationReady && !first && (episode.directSource ||
        !CjguiCaretSnapshotAuthorityMatchesActual(ctx,episode.presentationActual))) {
        // Nothing waits for this completed episode. A later key uses the
        // current client or the ordinary owner-edit queue.
        ctx.pointerPresentationEpisode=nil;
        return 0;
    }
    BOOL samePrefix=first.dependency==CjguiOriginalKeyPointerPresentation && first.presentationEpisode==episode;
    if(first && !samePrefix && (episode.presentationReady || !episode.directSource))return 0;
    if(samePrefix && first.refusalReason)return 0;
    if((event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) ||
        (event.type!=NSEventTypeKeyUp && (event.type!=NSEventTypeKeyDown ||
        !CjguiEventCanProduceOrdinaryTextRange(event))))return 0;
    uint64_t charge=256+[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.dependency=CjguiOriginalKeyPointerPresentation;input.pointerTerminal=t;
    input.presentationPredecessor=episode.presentationTerminal;input.presentationEpisode=episode;
    input.event=event;input.window=ctx.window;input.chargedBytes=charge;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration};
    if(episode.presentationReady) {
        input.originalA=first ? first.originalA : episode.presentationActual;
        input.completedB=first ? first.completedB : episode.presentationActual;
        input.publicationB=first ? first.publicationB : episode.presentationActual;
        input.branch=first ? first.branch : episode.presentationBranch;input.completedHandoff=first.completedHandoff;
        input.waitingRange=first.waitingRange;input.waitingHandoff=first.waitingHandoff;
    }
    if(o.inputProxy.hasMarkedText && !CjguiOriginalPresentationMarkedSourceIsCurrent(ctx,input,input.branch.result))return 0;
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:episode.presentationTerminal.nodeId projectionVersion:episode.presentationTerminal.projectionVersion
        resourceId:episode.presentationTerminal.resourceId nodeKind:episode.presentationTerminal.nodeKind];
    q.originalCommandKey=input;[ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=charge;
    if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_POINTER_PRESENTATION_CUSTODY phase=held composition=%llu key=%u event_time=%.9f mono_ns=%llu\n",
        (unsigned long long)episode.presentationTerminal.compositionId,event.keyCode,event.timestamp,
        (unsigned long long)CjguiOwnerTraceNanoseconds());
    CjguiOwnerPumpTicketNoteWork(ctx);return 1;
}

static int CjguiRetainOriginalMoveKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiOriginalCommandKey *first) {
    CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
    CJGuiInternalQueuedInteraction *move=t.lastMove;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    if (!t || !move || t.window!=ctx.window || t.generation!=ctx.sessionGeneration ||
        !o.pointerCaptureActive || o.pointerCaptureGestureEpoch!=move.pointerStreamBindingEpoch ||
        move.pointerStreamSessionGeneration!=ctx.sessionGeneration || !t.lastMoveSequence ||
        move.pointerStreamLastSequence!=t.lastMoveSequence || NSApp.keyWindow!=ctx.window) return 0;
    // Escape must reach the existing pointer CANCEL producer immediately.
    if (event.type==NSEventTypeKeyDown && event.keyCode==53 &&
        !(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))) return 0;
    if (!first && (event.type!=NSEventTypeKeyDown || !CjguiEventCanProduceOrdinaryTextRange(event) ||
        (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)))) return 0;
    if (!first && t.lastMoveDisposition==1) return 0;
    if (t.lastMoveDisposition==2) {
        // An already refused placeholder must not swallow an unrelated
        // window shortcut while it waits for the ordinary FIFO retirement.
        if(first.refusalReason && (event.modifierFlags & NSEventModifierFlagCommand))return 0;
        // A failed MOVE cannot grant its stale selection. Retire that exact
        // capture so subsequent ordinary typing can use the actual client.
        if(!first && o.pointerCaptureActive && o.pointerCaptureGestureEpoch==move.pointerStreamBindingEpoch) {
            CjguiCancelRefusedMoveCapture(ctx,t);
            CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
            if(!o.pointerCaptureActive && actual && CjguiCaretSnapshotMatchesActual(ctx,actual))return 0;
        }
        return -1;
    }
    uint64_t charge=256+[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        CjguiCancelOriginalCommandKeys(ctx,nil,"pointer_move_original_key_capacity");
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.dependency=CjguiOriginalKeyPointerMove;input.pointerTerminal=t;
    input.pointerPredecessor=move;input.pointerPredecessorSequence=t.lastMoveSequence;
    input.event=event;input.window=ctx.window;input.chargedBytes=charge;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration};
    if (first && first.dependency==CjguiOriginalKeyPointerMove && first.pointerPredecessor==move &&
        first.pointerPredecessorSequence==input.pointerPredecessorSequence) {
        input.branch=first.branch;input.originalA=first.originalA;input.completedB=first.completedB;
        input.completedHandoff=first.completedHandoff;input.waitingRange=first.waitingRange;
        input.waitingHandoff=first.waitingHandoff;input.publicationB=first.publicationB;
    }
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:move.nodeId projectionVersion:move.projectionVersion
        resourceId:move.resourceId nodeKind:move.nodeKind];
    q.originalCommandKey=input;[ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiOwnerPumpTicketNoteWork(ctx);return 1;
}

static int CjguiRetainMarkedMoveSuccessor(CJGuiInternalSession *ctx,NSEvent *event,CjguiOriginalCommandKey *first) {
    CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
    CjguiCaretInputBranch *branch=ctx.caretInputBranch;
    if(t.markedFromDirectInstalledMove && t.lastMove!=t.markedMove) {
        CJGuiInternalQueuedInteraction *a=t.markedMove,*b=t.lastMove;
        if(!ctx.composableSceneOverlay.pointerCaptureActive || t.originalEnd ||
            ctx.composableSceneOverlay.pointerCaptureGestureEpoch!=a.pointerStreamBindingEpoch ||
            !a.hasPrecisePointer || !b.hasPrecisePointer || !a.coordinateEpoch ||
            b.pointerStreamSessionGeneration!=a.pointerStreamSessionGeneration ||
            b.pointerStreamBindingEpoch!=a.pointerStreamBindingEpoch || b.coordinateEpoch!=a.coordinateEpoch ||
            b.coordinateSessionGeneration!=a.coordinateSessionGeneration || b.projectionVersion!=a.projectionVersion ||
            b.nodeId!=a.nodeId || b.resourceId!=a.resourceId || b.nodeKind!=a.nodeKind ||
            b.precisePointerX!=a.precisePointerX || b.precisePointerY!=a.precisePointerY ||
            b.pointerStreamPreviousSequence!=a.pointerStreamLastSequence ||
            ([ctx.pendingInteractions indexOfObjectIdenticalTo:b]==NSNotFound && t.lastMoveDisposition!=2))return 0;
    }
    if(!t.markedMove || !t.markedMoveSequence ||
        (first && (first.dependency!=CjguiOriginalKeyPointerMove || first.pointerTerminal!=t ||
            first.pointerPredecessor!=t.markedMove || first.pointerPredecessorSequence!=t.markedMoveSequence)))return 0;
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.dependency=CjguiOriginalKeyPointerMove;input.pointerTerminal=t;
    input.pointerPredecessor=t.markedMove;input.pointerPredecessorSequence=t.markedMoveSequence;
    input.event=event;input.window=ctx.window;input.branch=branch;input.originalA=branch.origin;
    input.completedB=branch.result;input.publicationB=branch.result;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration};
    if(!CjguiOriginalPointerMarkedSourceIsCurrent(ctx,input,branch.result))return 0;
    uint64_t charge=256+[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    input.chargedBytes=charge;
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:t.markedMove.nodeId projectionVersion:t.markedMove.projectionVersion
        resourceId:t.markedMove.resourceId nodeKind:t.markedMove.nodeKind];
    q.originalCommandKey=input;[ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiOwnerPumpTicketNoteWork(ctx);return 1;
}

