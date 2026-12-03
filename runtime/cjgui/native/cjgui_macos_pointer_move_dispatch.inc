// Settle only the original MOVE proof; the END matcher is deliberately separate.
static BOOL CjguiCompletePointerMove(CJGuiInternalSession *ctx,CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *t,CjguiCaretInputSnapshot *actual) {
    BOOL accepted=t && p.source &&
    p.window==t.window && p.generation==t.generation && p.original.pointerStreamSessionGeneration==t.generation &&
    p.original.pointerStreamBindingEpoch==t.originalBegin.pointerStreamBindingEpoch &&
    p.original.coordinateEpoch==t.originalBegin.coordinateEpoch &&
    p.original.coordinateSessionGeneration==t.originalBegin.coordinateSessionGeneration &&
    p.original.nodeId==t.originalBegin.nodeId && p.original.resourceId==t.originalBegin.resourceId &&
    p.original.nodeKind==t.originalBegin.nodeKind;
    CjguiSetPointerMoveDisposition(t,p.original,accepted ? 1 : 2);
    CjguiCaretInputBranch *moveBranch=nil;
    BOOL hasMatching=NO;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(input.dependency==CjguiOriginalKeyPointerMove && input.pointerTerminal==t &&
            input.pointerPredecessor==p.original && input.pointerPredecessorSequence==p.original.pointerStreamLastSequence &&
            !input.phase && !input.refusalReason) {hasMatching=YES;break;}
    }
    // Rejecting the former branch removes its own queued interactions.
    // Never mutate this collection from inside fast enumeration.
    if(accepted && hasMatching) {
        if(ctx.caretInputBranch)CjguiRejectCaretInputBranch(ctx,ctx.caretInputBranch,"pointer_move_actual_choice");
        moveBranch=[CjguiCaretInputBranch new];moveBranch.origin=p.source;moveBranch.result=actual;moveBranch.valid=YES;
        moveBranch.settledSequence=ctx.lastVerticalInputSequence;moveBranch.lastProducedSequence=moveBranch.settledSequence;
        ctx.caretInputBranch=moveBranch;
    }
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(input.dependency!=CjguiOriginalKeyPointerMove ||
            input.pointerPredecessor!=p.original || input.pointerPredecessorSequence!=p.original.pointerStreamLastSequence ||
            input.phase || input.refusalReason)continue;
        if(!accepted || input.pointerTerminal!=t) {
            input.refusalReason=@"original_pointer_move_completion_identity";continue;
        }
        if(!moveBranch) {input.refusalReason=@"original_pointer_move_branch_unavailable";continue;}
        input.originalA=p.source;input.branch=moveBranch;input.completedB=actual;input.publicationB=actual;
    }
    return accepted;
}

static BOOL CjguiMoveMatchesOrigin(CJGuiInternalQueuedInteraction *q,CjguiInternalPointerSelectionOrigin v) {
    // Zero means the coordinate sideband was unavailable or had a different
    // generation. This matcher only refuses input; it never authorizes B.
    return q && q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
        q.pointerStreamPhase==v.phase && q.pointerStreamSessionGeneration==v.generation &&
        q.pointerStreamBindingEpoch==v.gesture && q.pointerStreamFirstSequence==v.first &&
        q.pointerStreamLastSequence==v.last && q.pointerStreamPreviousSequence==v.previous &&
        q.coordinateEpoch && (!v.coordinate || q.coordinateEpoch==v.coordinate) &&
        q.projectionVersion==v.scene && q.nodeId==v.nodeId &&
        q.resourceId==v.resourceId && q.nodeKind==v.nodeKind && v.first;
}
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_selection_update_origin(
    uint64_t session,const CjguiInternalPointerSelectionOrigin *origin) {
    if(!origin)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalPointerSelectionOrigin v=*origin;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
        if(!t || t.generation!=v.generation || t.window!=ctx.window ||
            t.originalBegin.pointerStreamBindingEpoch!=v.gesture)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        if(CjguiMoveMatchesOrigin(p.original,v) && (p.actualB || p.chargedBytes))
            return CJGUI_INTERNAL_RENDERER_OK;
        BOOL matched=NO;CJGuiInternalQueuedInteraction *refused=nil;
        if(CjguiMoveMatchesOrigin(t.lastMove,v) && t.lastMoveSequence==v.last && t.lastMoveDisposition==0) {
            refused=t.lastMove;CjguiSetPointerMoveDisposition(t,t.lastMove,2);matched=YES;
        }
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if(input.dependency==CjguiOriginalKeyPointerMove && input.pointerTerminal==t && !input.phase &&
                !input.completedB && input.pointerPredecessorSequence==v.last &&
                CjguiMoveMatchesOrigin(input.pointerPredecessor,v)) {
                input.refusalReason=@"original_pointer_move_dispatch_refused";matched=YES;
                refused=input.pointerPredecessor;
            }
        }
        if(matched) {
            CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(ctx);
            if(!CjguiRefusedMoveHasProvenLiveSuccessor(ctx,t,refused,source))
                CjguiCancelRefusedMoveCapture(ctx,t);
            CjguiOwnerPumpTicketNoteWork(ctx);
        }
        return matched ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    });
}


static BOOL CjguiPointerPresentationIdentity(CJGuiInternalSession *ctx,CjguiPointerPresentationEpisode *episode,
    uint64_t window,uint64_t composition,uint64_t binding,uint64_t node,int64_t resource,uint32_t kind) {
    CJGuiInternalQueuedInteraction *q=episode.presentationTerminal;
    CjguiPointerTerminalCustody *pointer=episode.pointer;
    NSWindow *owner=pointer ? pointer.window : episode.directSource.window;
    uint64_t generation=pointer ? pointer.generation : episode.directSource.selection.candidate.rendererSessionGeneration;
    return episode && q && episode==ctx.pointerPresentationEpisode &&
        owner && owner==ctx.window && generation==ctx.sessionGeneration &&
        episode.presentationWindow==window && window &&
        q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION &&
        q.compositionPhase==CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT &&
        q.compositionId==composition && composition && q.bindingEpoch==binding && binding &&
        q.nodeId==node && q.resourceId==resource && q.nodeKind==kind &&
        kind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
}
static BOOL CjguiPointerPresentationDecisionMatches(CjguiPointerPresentationEpisode *episode,
    int64_t seq,int64_t ticket,int64_t context,int64_t version,int64_t mirror,
    int64_t revision,int64_t anchor,int64_t focus) {
    return episode.presentationAccepted && episode.presentationSeq==seq && episode.presentationTicket==ticket &&
        episode.presentationContext==context && episode.presentationVersion==version && episode.presentationMirror==mirror &&
        episode.presentationRevision==revision && episode.presentationAnchor==anchor && episode.presentationFocus==focus;
}
CjguiInternalRendererStatus cjgui_internal_renderer_accept_pointer_presentation_commit(
    uint64_t session,uint64_t window,uint64_t composition,uint64_t binding,uint64_t node,
    int64_t resource,uint32_t kind,int64_t seq,int64_t ticket,int64_t context,int64_t version,
    int64_t mirror,int64_t revision,int64_t anchor,int64_t focus) {
    if(seq<0 || ticket<0 || context<0 || version<0 || mirror<0 || revision<0 || anchor<0 || focus<0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
        if(!CjguiPointerPresentationIdentity(ctx,episode,window,composition,binding,node,resource,kind) ||
            !CjguiPresentationEpisodeClientIsCurrent(ctx,episode) ||
            episode.presentationRefused || ctx.destroyed || ctx.closeRequested || !ctx.window.isKeyWindow)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *before=episode.directSource.selection;
        if(before && (binding!=ctx.ownedTextSessionBindingEpoch || before.candidate.contextEpoch!=(uint64_t)context ||
            before.acceptedVersion<0 || version<before.acceptedVersion || version-before.acceptedVersion>1))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(episode.presentationAccepted)return CjguiPointerPresentationDecisionMatches(episode,seq,ticket,context,version,mirror,
            revision,anchor,focus) ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        episode.presentationSeq=seq;episode.presentationTicket=ticket;episode.presentationContext=context;
        episode.presentationVersion=version;episode.presentationMirror=mirror;episode.presentationRevision=revision;
        episode.presentationAnchor=anchor;episode.presentationFocus=focus;episode.presentationAccepted=YES;
        if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
            "CJGUI_POINTER_PRESENTATION_CUSTODY phase=accepted composition=%llu ticket=%lld version=%lld mono_ns=%llu\n",
            (unsigned long long)composition,(long long)ticket,(long long)version,
            (unsigned long long)CjguiOwnerTraceNanoseconds());
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_presentation_commit(
    uint64_t session,uint64_t window,uint64_t composition,uint64_t binding,uint64_t node,
    int64_t resource,uint32_t kind,int64_t seq,int64_t ticket,int64_t context,int64_t version,
    int64_t mirror,int64_t revision,int64_t anchor,int64_t focus,
    const CjguiInternalSelectionTransferReceipt *receipt,int64_t installedRevision) {
    if(!receipt)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalSelectionTransferReceipt r=*receipt;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
        CjguiPointerTerminalCustody *t=episode.pointer;
        if(!CjguiPointerPresentationIdentity(ctx,episode,window,composition,binding,node,resource,kind) ||
            !CjguiPresentationEpisodeClientIsCurrent(ctx,episode) ||
            episode.presentationRefused || !CjguiPointerPresentationDecisionMatches(episode,seq,ticket,context,version,mirror,
                revision,anchor,focus))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalRendererStatus published=CjguiPublishInstalledSelectionOwnerOnMain(ctx,ctx.sessionGeneration,
            window,(uint64_t)context,&r,version,installedRevision,YES);
        if(published!=CJGUI_INTERNAL_RENDERER_OK)return published;
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        if(!actual || !CjguiCaretSnapshotMatchesActual(ctx,actual) || actual.candidate.nonce!=r.transferId ||
            actual.candidate.windowInstanceToken!=window || actual.candidate.contextEpoch!=(uint64_t)context ||
            actual.acceptedVersion!=version)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(episode.presentationReady)return CjguiOriginalCommandSnapshotsEqual(episode.presentationActual,actual) ?
            CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(ctx.caretInputBranch)CjguiRejectCaretInputBranch(ctx,ctx.caretInputBranch,"pointer_presentation_actual_choice");
        CjguiCaretInputBranch *branch=[CjguiCaretInputBranch new];
        branch.origin=actual;branch.result=actual;branch.valid=YES;
        branch.settledSequence=ctx.lastVerticalInputSequence;branch.lastProducedSequence=branch.settledSequence;
        ctx.caretInputBranch=branch;episode.presentationActual=actual;episode.presentationBranch=branch;episode.presentationReady=YES;
        if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
            "CJGUI_POINTER_PRESENTATION_CUSTODY phase=ready composition=%llu ticket=%lld transfer=%llu version=%lld mono_ns=%llu\n",
            (unsigned long long)composition,(long long)ticket,(unsigned long long)r.transferId,(long long)version,
            (unsigned long long)CjguiOwnerTraceNanoseconds());
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if(input.dependency!=CjguiOriginalKeyPointerPresentation || input.presentationEpisode!=episode ||
                input.presentationPredecessor!=episode.presentationTerminal ||
                input.phase || input.refusalReason)continue;
            input.originalA=actual;input.branch=branch;input.completedB=actual;input.publicationB=actual;
        }
        if(t.lastMoveDisposition==2 && ctx.composableSceneOverlay.pointerCaptureActive &&
            ctx.composableSceneOverlay.pointerCaptureGestureEpoch==t.originalBegin.pointerStreamBindingEpoch) {
            episode.presentationCancelling=YES;
            @try { CjguiCancelRefusedMoveCapture(ctx,t); } @finally { episode.presentationCancelling=NO; }
        }
        // The actual commit restore now owns the text position. A rejected UP
        // from this same, already released gesture cannot claim a later key.
        if(t==ctx.pointerTerminalCustody && t.originalEnd && t.refusalReason && !t.completed &&
            !ctx.composableSceneOverlay.pointerCaptureActive) {
            CjguiRetirePointerTerminalCharge(ctx,t);
            ctx.pointerTerminalCustody=nil;
        }
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_presentation_commit(
    uint64_t session,uint64_t window,uint64_t composition,uint64_t binding,uint64_t node,
    int64_t resource,uint32_t kind) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
        if(!CjguiPointerPresentationIdentity(ctx,episode,window,composition,binding,node,resource,kind))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(episode.presentationReady)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        episode.presentationRefused=YES;
        if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
            "CJGUI_POINTER_PRESENTATION_CUSTODY phase=refused composition=%llu mono_ns=%llu\n",
            (unsigned long long)composition,(unsigned long long)CjguiOwnerTraceNanoseconds());
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if(input.dependency==CjguiOriginalKeyPointerPresentation && input.presentationEpisode==episode &&
                input.presentationPredecessor==episode.presentationTerminal && !input.phase)
                input.refusalReason=@"pointer_presentation_commit_refused";
        }
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
