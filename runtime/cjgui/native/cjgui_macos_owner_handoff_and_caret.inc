CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_seal(uint64_t session,uint64_t id,
    int64_t afterVersion,int64_t revision,int64_t anchor,int64_t focus,int64_t editTicket) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h.valid || h.identity!=id || h.generation!=ctx.sessionGeneration ||
            afterVersion<h.beforeVersion ||
            (h.purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY ?
                (afterVersion!=h.beforeVersion || revision<=h.sourceReceiptOwnerRevision || editTicket!=-1 || h.completionPolicy!=0) :
                (afterVersion==h.beforeVersion && h.completionPolicy!=1)) || revision<0 || anchor<0 || focus<0)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.sealed)return h.afterVersion==afterVersion && h.choiceRevision==revision &&
            h.anchorByte==anchor && h.focusByte==focus && h.editTicket==editTicket
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.sourceCompositionCommit && (editTicket<0 || h.beforeVersion==INT64_MAX ||
        afterVersion!=h.beforeVersion+1 || !CjguiSourceCompositionPostIsCurrent(ctx,h.sourceCompositionCommit)))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if(h.rangeNonce && ctx.installedRangeObservedAckSequence<h.cutoffRange)
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        if(h.rangeNonce && (ctx.installedRangeBasis.candidate.nonce!=h.rangeNonce ||
            ctx.installedRangeObservedAckVersion!=afterVersion))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        h.afterVersion=afterVersion;h.choiceRevision=revision;h.anchorByte=anchor;h.focusByte=focus;
        CjguiFrameCadenceChoice(ctx,anchor,focus,revision);
        h.editTicket=editTicket;h.sealed=YES;
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_SEAL id=%llu after=%lld revision=%lld source=%lld:%lld receipt=%lld\n",
            (unsigned long long)id,(long long)afterVersion,(long long)revision,
            (long long)anchor,(long long)focus,(long long)editTicket);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_accept_owner_command_receipt(uint64_t session,uint64_t id,
    uint64_t generation,uint64_t sequence,uint64_t previous,int64_t beforeVersion,int64_t afterVersion,
    int64_t revision,int64_t anchor,int64_t focus,uint32_t applied) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h.valid || !h.sealed || h.completed || h.identity!=id || h.generation!=generation ||
            generation!=ctx.sessionGeneration || h.completionPolicy!=1 || h.caretInputSequence!=sequence ||
            h.ownerInputPrevious!=previous || previous==UINT64_MAX || previous+1!=sequence ||
            h.beforeVersion!=beforeVersion || h.afterVersion!=afterVersion || h.choiceRevision!=revision ||
            h.anchorByte!=anchor || h.focusByte!=focus || applied>1 ||
            (applied ? (beforeVersion==INT64_MAX || afterVersion!=beforeVersion+1) : afterVersion!=beforeVersion))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.ownerReceiptAccepted)return CJGUI_INTERNAL_RENDERER_OK;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        if(!CjguiInteractionHasOwnerReceiptPolicy(active) || active.caretInputBranch!=h.branch ||
            active.inputSessionGeneration!=generation || active.inputSequence!=sequence ||
            active.inputPreviousSequence!=previous || active.commandSource.originSerial!=h.ownerCommandOrigin.originSerial ||
            active.commandSource.declarationToken!=h.ownerCommandOrigin.declarationToken ||
            ctx.ownedTextSessionBindingEpoch!=h.bindingEpoch)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        h.ownerReceiptAccepted=YES;
        ctx.activeCaretNavigation=nil;
        fprintf(stderr,"CJGUI_OWNER_COMMAND_RECEIPT mono_ns=%llu id=%llu sequence=%llu previous=%llu before=%lld after=%lld applied=%u settled=%llu depth=%lu once=true\n",
            (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)id,(unsigned long long)sequence,
            (unsigned long long)previous,(long long)beforeVersion,(long long)afterVersion,applied,
            (unsigned long long)h.branch.settledSequence,(unsigned long)h.ownerReceiptDepth);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_retire_owner_command_presentation(uint64_t session,uint64_t id) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h.valid || !h.sealed || h.completed || h.identity!=id || h.completionPolicy!=1 || !h.ownerReceiptAccepted)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.installedBCommitted)return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        // Normal transfer cancellation owns its buffers/callbacks. Detach only
        // this obsolete display target, preserving every sealed owner result.
        h.transferId=0;h.installedB=nil;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_abort(uint64_t session,uint64_t id) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h || h.identity!=id)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiRetireOwnerHandoff(ctx,h,"owner_authority_superseded");return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_state(uint64_t session,uint64_t id) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        return h.valid && !h.completed && h.identity==id && h.generation==ctx.sessionGeneration
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_bind(uint64_t session,uint64_t id,uint64_t transfer) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
        if(!h.valid || !h.sealed || h.completed || h.identity!=id || !h.branch.valid ||
            ctx.caretInputBranch!=h.branch || h.generation!=ctx.sessionGeneration ||
            !c || c.transferId!=transfer || !c.bInputBasis ||
            c.bInputBasis.candidate.ownerVersion!=h.afterVersion ||
            c.bInputBasis.candidate.contextEpoch!=h.contextEpoch ||
            c.bInputBasis.candidate.windowInstanceToken!=h.windowToken ||
            (c.candidateSceneTransfer && c.ownerSelectionRevision!=h.choiceRevision) ||
            c.proxy!=h.initialA.proxy || c.aProxyGeneration!=h.initialA.proxyGeneration ||
            ![[c.aBody.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:h.initialA.body])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.sourceCompositionCommit && !CjguiSourceCompositionTransferMatches(ctx,h,c))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint32_t state=0,refs=0;uint8_t cancelled=0;
        if(cjgui_internal_renderer_selection_transfer_state(session,transfer,&state,&cancelled,&refs)!=0 ||
            cancelled || state!=CJGUI_SELECTION_TRANSFER_PREPARING)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.ownerHandoff=h;h.transferId=transfer;
        if(h.completionPolicy==1 && getenv("CJGUI_EARLY_KEY_TRACE"))
            fprintf(stderr,"CJGUI_OWNER_HISTORY_INSTALL_BOUND mono_ns=%llu id=%llu transfer=%llu owner=%lld\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)h.identity,
                (unsigned long long)transfer,(long long)h.afterVersion);
        if (CjguiFallbackTraceEnabled()) cjgui_internal_renderer_fallback_trace(session,ctx.sessionGeneration,id,
            0,11,0,ctx.composableSceneVersion,0,0,h.bindingEpoch,transfer,c.aObservedAckVersion,
            (int64_t)h.contextEpoch,h.rangeNonce,h.cutoffRange,0,0,0);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_complete(uint64_t session,uint64_t id,
    uint64_t transfer,int64_t version,int64_t revision,int64_t anchor,int64_t focus) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        CjguiInstalledRangeState *b=ctx.installedRangeBasis;
        // A genuinely unchanged callback can settle against its still-real A.
        // This does not create an installed B for a changed owner/version.
        if(h.valid && h.sealed && !h.completed && h.identity==id && h.completionPolicy==1 &&
            h.ownerReceiptAccepted && h.beforeVersion==h.afterVersion && h.afterVersion==version &&
            h.presentationBeforeVersion==version && h.choiceRevision==revision &&
            h.anchorByte==anchor && h.focusByte==focus && h.sourceReceiptOwnerVersion==version &&
            h.sourceReceiptOwnerRevision==revision && ctx.selectionReceiptOwnerVersion==version &&
            ctx.selectionReceiptOwnerRevision==revision && ctx.selectionReceiptTransferId==transfer &&
            h.generation==ctx.sessionGeneration && h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
            h.branch.valid && ctx.caretInputBranch==h.branch &&
            h.initialA.candidate.nonce==transfer && CjguiCaretSnapshotMatchesActual(ctx,h.initialA)) {
            CjguiCaretInputSnapshot *actual=h.initialA;
            h.branch.result=actual;h.branch.settledSequence=h.caretInputSequence;h.completed=YES;
            ctx.retainedAfterCaretInputBytes-=h.chargedBytes;h.chargedBytes=0;h.initialA=nil;
            ctx.ownerSelectionHandoff=nil;ctx.composableSceneOverlay.sourceInputParked=NO;
            fprintf(stderr,"CJGUI_OWNER_COMMAND_UNCHANGED mono_ns=%llu id=%llu through=%llu owner=%lld actual_original_install=%llu\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)id,
                (unsigned long long)h.caretInputSequence,(long long)version,(unsigned long long)transfer);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        BOOL readingSelection = h.purpose == CJGUI_OWNER_HANDOFF_SELECTION_ONLY && h.caretInputSequence != 0;
        if (readingSelection) {
            const char *failure = CjguiSourcePointerSelectionFailure(ctx, h);
            if (!failure && (h.identity != id || h.transferId != transfer || h.afterVersion != version ||
                h.choiceRevision != revision || h.anchorByte != anchor || h.focusByte != focus))
                failure = "selection_directional_choice";
            if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE")) {
                fprintf(stderr, "CJGUI_SOURCE_READING_HANDOFF id=%llu sequence=%llu transfer=%llu "
                    "binding_A=%llu binding_B=%llu committed=%d reason=%s\n",
                    (unsigned long long)id, (unsigned long long)h.caretInputSequence, (unsigned long long)transfer,
                    (unsigned long long)h.bindingEpoch, (unsigned long long)h.installedB.candidate.bindingEpoch,
                    h.installedBCommitted, failure ?: "installed");
            }
            if (failure) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        } else if(!h.valid || !h.sealed || h.completed || h.identity!=id || h.transferId!=transfer ||
            h.afterVersion!=version || h.choiceRevision!=revision || h.anchorByte!=anchor || h.focusByte!=focus ||
            !h.branch.valid || ctx.caretInputBranch!=h.branch || !b.hasReceipt ||
            b.selectionTransferId!=transfer || b.candidate.nonce!=transfer ||
            b.candidate.contextEpoch!=h.contextEpoch || b.candidate.windowInstanceToken!=h.windowToken ||
            ctx.installedRangeObservedAckVersion!=version ||
            !CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *actual=h.installedB;
        if(!h.installedBCommitted || h.installedBRootIdentity!=id ||
            h.installedBRequestedChoiceRevision!=revision || !actual || actual.candidate.nonce!=transfer ||
            !CjguiCaretSnapshotMatchesActual(ctx,actual) || ![actual.body isEqualToData:b.sourceUtf8])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.caretInputSequence && h.completionPolicy==1) {
            if(!h.ownerReceiptAccepted || h.ownerInputPrevious==UINT64_MAX ||
                h.ownerInputPrevious+1!=h.caretInputSequence || h.caretInputSequence<h.branch.settledSequence)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        } else if(h.caretInputSequence && !readingSelection) {
            CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
            CjguiCaretInputSnapshot *installed=active.caretInstalledResult;
            if(active.inputSequence!=h.caretInputSequence || active.caretInputBranch!=h.branch ||
                !active.caretEditApplied || active.caretEditBeforeVersion!=h.beforeVersion ||
                active.caretEditAfterVersion!=h.afterVersion || !installed ||
                installed.candidate.nonce!=transfer || installed.acceptedVersion!=version ||
                !CjguiCaretSnapshotMatchesActual(ctx,installed))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            // This is the immutable B recorded by this original selector's
            // actual install, not a later mirror/scene used to reconstruct it.
            actual=installed;
        }
        CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
        if (draft.handoffIdentity == id) {
            if (CjguiDeferredDraftInstalledSuccessor(ctx, draft, h) == actual) {
                [draft recordAuthorizedSuccessor:actual];
                if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
                    fprintf(stderr, "CJGUI_OPENING_DRAFT_HANDOFF phase=installed draft=%llu id=%llu transfer=%llu mono_ns=%llu\n",
                        (unsigned long long)draft.identity, (unsigned long long)id, (unsigned long long)transfer,
                        (unsigned long long)CjguiOwnerTraceNanoseconds());
                }
            } else {
                CjguiDetachDeferredTextDraft(ctx);
            }
        }
        CjguiSourceCompositionCommit *commit=h.sourceCompositionCommit;
        if(commit && (!commit.valid || ctx.sourceCompositionContinuation!=commit || commit.handoff!=h ||
            commit.choiceEpoch!=ctx.sourceCompositionChoiceEpoch || commit.window!=ctx.window ||
            commit.host!=ctx.composableSceneOverlay.inputHost || ![ctx.window isKeyWindow] ||
            h.editTicket<0 || h.installedBSourceNonce!=commit.before.candidate.nonce ||
            h.installedBSourceAckSequence!=commit.before.acceptedSequence ||
            h.installedBSourceAckVersion!=commit.before.acceptedVersion ||
            ctx.selectionReceiptOwnerRevision!=revision))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        h.branch.result=actual;h.completed=YES;
        if(commit) {
            commit.ready=YES;
            if(getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_SOURCE_COMPOSITION_CUSTODY phase=installed id=%llu handoff=%llu transfer=%llu owner=%lld source=%lld:%lld mono_ns=%llu\n",
                    (unsigned long long)commit.composition,(unsigned long long)id,(unsigned long long)transfer,
                    (long long)version,(long long)anchor,(long long)focus,(unsigned long long)CjguiOwnerTraceNanoseconds());
        }
        CjguiCompleteOriginalCommandKeys(ctx,h,actual);
        if(h.completionPolicy==1) {
            h.branch.settledSequence=h.caretInputSequence;
            fprintf(stderr,"CJGUI_OWNER_COMMAND_PRESENTED mono_ns=%llu id=%llu through=%llu owner=%lld transfer=%llu actual_B=true\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)h.identity,
                (unsigned long long)h.caretInputSequence,(long long)h.afterVersion,(unsigned long long)transfer);
        }
        CjguiOwnerSelectionHandoff *node=h;
        for(NSUInteger n=0;node && n<kCjguiPendingInteractionCapacity;n++) {
            CjguiOwnerSelectionHandoff *previous=node.ownerCommandPredecessor;
            if(node!=h)node.presentationCoveredBySuccessor=h.identity;
            ctx.retainedAfterCaretInputBytes-=node.chargedBytes;node.chargedBytes=0;node.initialA=nil;
            node.ownerCommandPredecessor=nil;node=previous;
        }
        ctx.ownerSelectionHandoff=nil;ctx.composableSceneOverlay.sourceInputParked=NO;
        CjguiFinishUnusedSourceComposition(ctx,commit);
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_COMPLETE id=%llu transfer=%llu owner=%lld original_origin=%lld cutoff=%llu\n",
            (unsigned long long)id,(unsigned long long)transfer,(long long)version,
            (long long)h.branch.origin.acceptedVersion,(unsigned long long)h.cutoffCaret);
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiCaretBranchWaitsForOwnerFirstPaste(CJGuiInternalSession *ctx,
    CjguiCaretInputBranch *branch) {
    if (!branch.valid || branch != ctx.caretInputBranch ||
        ctx.installedRangeObservedAckSequence >= ctx.installedRangeLocalTailSequence) return NO;
    CjguiInstalledRangeIntentState *intent = ctx.claimedInstalledRangeIntent;
    if (!intent) intent = ctx.pumpedInstalledRangeInteraction.installedRangeIntent;
    if (!intent) {
        for (CJGuiInternalQueuedInteraction *entry in ctx.pendingInteractions) {
            if (entry.installedRangeIntent.value.seq == ctx.installedRangeLocalTailSequence) {
                intent = entry.installedRangeIntent;
                break;
            }
        }
    }
    return intent && !intent.settled && intent.caretInputBranch == branch &&
        intent.value.flags == kCjguiInstalledRangeOwnerFirstPasteWithChoice &&
        intent.value.seq == ctx.installedRangeLocalTailSequence &&
        intent.value.nonce == branch.origin.candidate.nonce &&
        intent.value.previousSeq == branch.origin.acceptedSequence &&
        intent.value.observedAckVersion == branch.origin.acceptedVersion &&
        CjguiFrozenCaretSourceMatchesActual(ctx, branch.origin);
}

static BOOL CjguiRetainAfterCaretText(CJGuiInternalComposableInputProxy *proxy,
    id argument, NSRange replacementRange, uint32_t kind) {
    CJGuiInternalComposableSceneOverlay *overlay=proxy.composableOverlay;
    CJGuiInternalSession *ctx=overlay.session;
    CjguiCaretInputBranch *branch=ctx.caretInputBranch;
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    BOOL rootPending=h.valid && !h.completed && branch==h.branch;
    if(!branch || !branch.valid || ctx.materializingAfterCaretInput) return NO;
    if(branch.lastProducedSequence==branch.settledSequence && !rootPending &&
        !CjguiCaretBranchWaitsForOwnerFirstPaste(ctx, branch)) {
        // Publication settles the root, not the original admitted suffix.
        // A new producer must remain behind any earlier held text; otherwise
        // its local range tail prevents that FIFO head from ever reaching ACK.
        BOOL heldText=NO;
        for(CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            if(queued.afterCaretTextInput.branch==branch) { heldText=YES;break; }
        }
        if(!heldText)return NO;
    }
    NSString *payload=CjguiInputArgumentText(argument) ?: @"";
    uint64_t payloadBytes=[payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t bodyBytes=[proxy.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    // Reserve the one bounded handoff copy before admission. Native releases
    // its source/payload only after the consumer confirms owning that copy.
    uint64_t charged=(payloadBytes<=kCjguiAfterCaretByteCapacity && bodyBytes<=kCjguiAfterCaretByteCapacity)
        ? 2*payloadBytes+bodyBytes : UINT64_MAX;
    if(payloadBytes>kCjguiAfterCaretByteCapacity || bodyBytes>kCjguiAfterCaretByteCapacity ||
        charged>kCjguiAfterCaretByteCapacity ||
        ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charged ||
        ctx.nextCaretRecoveryId>=((1ull<<48)-1) ||
        CjguiPendingInteractionOccupancy(ctx)>=
            kCjguiPendingInteractionCapacity) {
        ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_CARET_INPUT_NOT_ADMITTED reason=capacity generation=%llu wrote_proxy=false\n",
            (unsigned long long)ctx.sessionGeneration);
        return YES;
    }
    CjguiAfterCaretTextInput *input=[CjguiAfterCaretTextInput new];
    input.branch=branch;input.origin=CjguiCaptureCaretInputSnapshot(ctx);
    if(!input.origin) {
        ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_CARET_INPUT_NOT_ADMITTED reason=origin_unavailable wrote_proxy=false\n");
        return YES;
    }
    input.payload=payload;input.replacementRange=replacementRange;input.kind=kind;
    input.ownerHandoff=rootPending ? h : nil;
    input.previousSequence=branch.lastProducedSequence;input.chargedBytes=charged;
    input.recoveryId=++ctx.nextCaretRecoveryId;
    CjguiInternalInstalledRangeCandidate origin=input.origin.candidate;
    CJGuiInternalQueuedInteraction *queued=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:origin.nodeId projectionVersion:origin.installedSceneVersion
        resourceId:origin.resourceId nodeKind:overlay.activeNodeKind];
    queued.afterCaretTextInput=input;
    queued.ownerHandoff=input.ownerHandoff;
    ctx.retainedAfterCaretInputBytes+=charged;
    [ctx.pendingInteractions addObject:queued];
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(rootPending)fprintf(stderr,"CJGUI_OWNER_HANDOFF_INPUT id=%llu kind=text previous=%llu original_A=%lld bytes=%llu\n",
        (unsigned long long)h.identity,(unsigned long long)input.previousSequence,
        (long long)input.origin.acceptedVersion,(unsigned long long)payloadBytes);
    fprintf(stderr,"CJGUI_CARET_INPUT_RETAINED generation=%llu after=%llu origin_nonce=%llu owner=%lld context=%llu binding=%llu proxy=%llu selection_revision=%llu source=%llu:%llu bytes=%llu implicit=%d\n",
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)input.previousSequence,
        (unsigned long long)origin.nonce,(long long)input.origin.acceptedVersion,
        (unsigned long long)origin.contextEpoch,(unsigned long long)origin.bindingEpoch,
        (unsigned long long)input.origin.proxyGeneration,(unsigned long long)input.origin.selectionRevision,
        (unsigned long long)origin.sourceStartByte,(unsigned long long)origin.sourceEndByte,
        (unsigned long long)payloadBytes,replacementRange.location==NSNotFound);
    return YES;
}

// A callback invalidated by reentrant focus/cancel/binding still has real
// system payload and frozen A. Preserve it through the existing recovery path;
// never let an unavailable RetainAfterCaret fall through to NSTextView on A/C.
static BOOL CjguiGuardButtonKeyCallback(CJGuiInternalComposableInputProxy *proxy,id argument,
    NSRange replacementRange,uint32_t kind) {
    CjguiButtonKeyInterpretation *scope=proxy.buttonKeyInterpretation;
    if (!scope) return NO;
    scope.callbacks++;
    CJGuiInternalSession *ctx=scope.session;
    if (proxy.composableOverlay.session==ctx && CjguiButtonKeySourceIsCurrent(ctx,scope)) {
        CjguiOriginalKeyDependency dependency=scope.completedOriginalKey.dependency;
        if (!proxy.hasMarkedText || (dependency!=CjguiOriginalKeyPointerEnd && dependency!=CjguiOriginalKeyPointerMove &&
            dependency!=CjguiOriginalKeySourceComposition && dependency!=CjguiOriginalKeyPointerPresentation))
            return NO;
        NSRange actual=CjguiResolvedPlatformReplacement(proxy,replacementRange);
        NSRange marked=proxy.markedRange;
        if (actual.location>=marked.location && actual.location<=NSMaxRange(marked) &&
            actual.length<=NSMaxRange(marked)-actual.location) return NO;
    }
    if(scope.completedOriginalKey)CjguiCancelOriginalCommandKeys(ctx,scope.command,
        "completed_original_source_invalidated_in_system_callback");
    NSString *payload=CjguiInputArgumentText(argument) ?: @"";
    uint64_t bytes=[payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t body=scope.source.body.length;
    uint64_t charge=(bytes<=kCjguiAfterCaretByteCapacity && body<=kCjguiAfterCaretByteCapacity)
        ? 2*bytes+body : UINT64_MAX;
    if (charge>kCjguiAfterCaretByteCapacity ||
        ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        ctx.nextCaretRecoveryId>=((1ull<<48)-1)) {
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_BUTTON_KEY_CALLBACK_NOT_ADMITTED reason=recovery_capacity wrote_proxy=false\n");
        return YES;
    }
    CjguiAfterCaretTextInput *input=[CjguiAfterCaretTextInput new];
    input.branch=scope.handoff.branch;input.ownerHandoff=scope.handoff;input.origin=scope.source;
    input.payload=payload;input.replacementRange=replacementRange;input.kind=kind;
    input.previousSequence=scope.previousSequence;input.chargedBytes=charge;input.recoveryId=++ctx.nextCaretRecoveryId;
    input.refusalReason=@"button_key_source_invalidated_during_system_context";
    if (!ctx.rejectedAfterCaretInputs) ctx.rejectedAfterCaretInputs=[NSMutableArray array];
    [ctx.rejectedAfterCaretInputs addObject:input];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiOwnerPumpTicketNoteWork(ctx);
    fprintf(stderr,"CJGUI_BUTTON_KEY_CALLBACK_RECOVERY id=%llu kind=%u bytes=%llu wrote_proxy=false\n",
        (unsigned long long)scope.handoff.identity,kind,(unsigned long long)bytes);
    return YES;
}

// Package-private copy/confirm handoff. Metadata and payload always name the
// actual input origin; neither a new mirror nor a current caret interprets it.
// The fixed 21-word metadata is scalar-only, separate from Node/Event PODs.
CjguiInternalRendererStatus cjgui_internal_renderer_peek_caret_recovery(uint64_t session,
    uint64_t *metadata,uint32_t count) {
    if(!metadata || count!=21)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(metadata,0,21*sizeof(uint64_t));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        CjguiAfterCaretTextInput *input=ctx.rejectedAfterCaretInputs.firstObject;
        if(!input)return CJGUI_INTERNAL_RENDERER_OK;
        CjguiCaretInputSnapshot *origin=input.origin;
        if(!origin || !input.recoveryId)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalInstalledRangeCandidate c=origin.candidate;
        metadata[0]=input.recoveryId;metadata[1]=ctx.sessionGeneration;
        metadata[2]=c.windowInstanceToken;metadata[3]=c.bindingEpoch;metadata[4]=c.contextEpoch;
        metadata[5]=(uint64_t)origin.acceptedVersion;metadata[6]=c.sourceStartByte;metadata[7]=c.sourceEndByte;
        metadata[8]=origin.proxyGeneration;metadata[9]=origin.selectionRevision;
        metadata[10]=input.previousSequence;metadata[11]=input.kind;
        metadata[12]=[input.payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        metadata[13]=c.nodeId;metadata[14]=(uint64_t)c.resourceId;metadata[15]=c.nonce;
        metadata[16]=origin.selection.location;metadata[17]=origin.selection.length;
        metadata[18]=[input.refusalReason lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        metadata[19]=origin.acceptedSequence;metadata[20]=origin.nodeKind;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_copy_caret_recovery(uint64_t session,
    uint64_t generation,uint64_t recoveryId,uint8_t *payload,uint32_t payloadLength,
    uint8_t *reason,uint32_t reasonLength) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        CjguiAfterCaretTextInput *input=ctx.rejectedAfterCaretInputs.firstObject;
        if(ctx.sessionGeneration!=generation || !input || input.recoveryId!=recoveryId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *p=[input.payload dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        NSData *r=[input.refusalReason dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if(p.length!=payloadLength || r.length!=reasonLength ||
           (payloadLength && !payload) || (reasonLength && !reason))return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        if(payloadLength)memcpy(payload,p.bytes,payloadLength);
        if(reasonLength)memcpy(reason,r.bytes,reasonLength);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_finish_caret_recovery(uint64_t session,
    uint64_t generation,uint64_t recoveryId,uint32_t disposition) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        if(ctx.sessionGeneration!=generation || !recoveryId)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSNumber *key=@(recoveryId);
        if(disposition==1) {
            // Idempotent confirmation refers to this same retained copy.
            if(ctx.exportedCaretRecoveryBytes[key])return CJGUI_INTERNAL_RENDERER_OK;
            CjguiAfterCaretTextInput *input=ctx.rejectedAfterCaretInputs.firstObject;
            if(!input || input.recoveryId!=recoveryId)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            uint64_t bytes=[input.payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
            if(!ctx.exportedCaretRecoveryBytes)ctx.exportedCaretRecoveryBytes=[NSMutableDictionary dictionary];
            ctx.exportedCaretRecoveryBytes[key]=@(bytes);
            ctx.retainedAfterCaretInputBytes-=input.chargedBytes-bytes;
            [ctx.rejectedAfterCaretInputs removeObjectAtIndex:0];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(disposition==0 || disposition==2) {
            NSNumber *bytes=ctx.exportedCaretRecoveryBytes[key];
            if(!bytes)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            if(disposition==0)return CJGUI_INTERNAL_RENDERER_OK;
            ctx.retainedAfterCaretInputBytes-=bytes.unsignedLongLongValue;
            [ctx.exportedCaretRecoveryBytes removeObjectForKey:key];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_cancel_caret_prefix(uint64_t session,
    uint64_t windowToken,uint64_t bindingEpoch) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        CjguiCaretInputBranch *branch=ctx.caretInputBranch ?: ctx.activeCaretNavigation.caretInputBranch;
        if(!branch)return CJGUI_INTERNAL_RENDERER_OK;
        if(branch.origin.candidate.windowInstanceToken!=windowToken ||
           ctx.ownedTextSessionBindingEpoch!=bindingEpoch)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiRejectCaretInputBranch(ctx,branch,"input_binding_or_window_retiring");
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

// Owner terminal follows its real selection transaction. Merely dequeuing a
// physical key, advancing a scene, or reading the current mirror is insufficient.
CjguiInternalRendererStatus cjgui_internal_renderer_mark_caret_edit_applied(
    uint64_t session, uint64_t generation, uint64_t sequence, uint64_t previous,
    int64_t beforeVersion, int64_t afterVersion, uint64_t contextEpoch, uint64_t windowToken) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *active = ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch = active.caretInputBranch;
        if (ctx.sessionGeneration != generation || !active || !branch.valid ||
            active.inputSequence != sequence || active.inputPreviousSequence != previous ||
            branch.settledSequence != previous || branch.result.acceptedVersion != beforeVersion ||
            beforeVersion == INT64_MAX || afterVersion != beforeVersion + 1 ||
            branch.result.candidate.contextEpoch != contextEpoch ||
            branch.result.candidate.windowInstanceToken != windowToken ||
            (!(active.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
               ([active.formText isEqualToString:@"deleteBackward"] ||
                [active.formText isEqualToString:@"deleteForward"])) &&
             !CjguiInteractionIsTextHistory(active)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (active.caretEditApplied && (active.caretEditBeforeVersion != beforeVersion ||
            active.caretEditAfterVersion != afterVersion)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        active.caretEditApplied = YES;
        active.caretEditBeforeVersion = beforeVersion;
        active.caretEditAfterVersion = afterVersion;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

// Observes cancellation of exactly the original producer. A retired input is
// not a successful finish and cannot authorize another owner write.
CjguiInternalRendererStatus cjgui_internal_renderer_caret_input_terminal(uint64_t session,
    uint64_t generation,uint64_t sequence,uint64_t previous,uint8_t *outRetired) {
    if(!outRetired || !generation || !sequence)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outRetired=0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(ctx.sessionGeneration!=generation)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(ctx.retiredCaretGeneration==generation && ctx.retiredCaretSequence==sequence &&
            ctx.retiredCaretPrevious==previous) {
            *outRetired=1;return CJGUI_INTERNAL_RENDERER_OK;
        }
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        return active && active.inputSessionGeneration==generation && active.inputSequence==sequence &&
            active.inputPreviousSequence==previous ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_caret_input(uint64_t session,
    uint64_t generation,uint64_t sequence,uint64_t previous,uint32_t outcome,
    uint64_t nonce,uint64_t proxyGeneration,uint64_t selectionRevision,
    int64_t ownerVersion,uint64_t contextEpoch,uint64_t windowToken) {
    if(!generation || !sequence || previous==UINT64_MAX || previous+1!=sequence ||
        outcome<1 || outcome>3) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch=active.caretInputBranch;
        if(ctx.sessionGeneration!=generation || !active || !branch.valid ||
            active.inputSequence!=sequence || active.inputPreviousSequence!=previous ||
            branch.settledSequence!=previous) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(outcome==3) {
            CjguiRejectCaretInputBranch(ctx,branch,"owner_navigation_aborted");
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        if(!CjguiInstalledRangeBasisMatchesActual(ctx,overlay) ||
            ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
            ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
            basis.candidate.nonce!=nonce || ctx.installedRangeProxyGeneration!=proxyGeneration ||
            overlay.installedRangeSelectionRevision!=selectionRevision ||
            basis.candidate.contextEpoch!=contextEpoch || basis.candidate.windowInstanceToken!=windowToken ||
            branch.origin.candidate.contextEpoch!=contextEpoch ||
            branch.origin.candidate.windowInstanceToken!=windowToken ||
            ctx.installedRangeObservedAckVersion!=ownerVersion ||
            (active.caretEditApplied
                ? (outcome != 1 ||
                   (active.caretEditBeforeVersion != branch.result.acceptedVersion &&
                    !(active.caretInstalledResult==branch.result &&
                      branch.result.acceptedVersion==active.caretEditAfterVersion &&
                      branch.result.candidate.nonce==nonce)) ||
                   active.caretEditAfterVersion != ownerVersion)
                : branch.result.acceptedVersion != ownerVersion) ||
            (outcome==1 && (!basis.selectionTransferId || !basis.hasReceipt ||
                basis.candidate.nonce!=basis.selectionTransferId ||
                basis.selectionRevision!=selectionRevision ||
                !NSEqualRanges(overlay.inputProxy.selectedRange,
                    NSMakeRange(basis.actualSelectionStart16,
                        basis.actualSelectionEnd16-basis.actualSelectionStart16)))) ||
            (outcome==2 && !CjguiCaretSnapshotMatchesActual(ctx,branch.result)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        if(!actual || ![actual.body isEqualToData:basis.sourceUtf8])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
        // Inject only after the actual installed-B and original-prefix checks.
        // No owner/native decision is changed; the next identical ACK proceeds.
        if(ctx.testCaretConfirmationPendingOnce) {
            uint32_t command=ctx.testCaretConfirmationPendingOnce;
            ctx.testCaretConfirmationPendingOnce=0;ctx.testCaretConfirmationHoldCount++;
            return command==3 ? CJGUI_INTERNAL_RENDERER_SCENE_STALE : CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
#endif
        CjguiOwnerSelectionHandoff *unchanged=branch.ownerHandoff;
        if(outcome==2 && unchanged.valid && !unchanged.sealed && !unchanged.completed &&
            unchanged.caretInputSequence==sequence) {
            if(unchanged.beforeVersion!=ownerVersion || unchanged.initialA.proxy!=actual.proxy ||
                unchanged.initialA.candidate.bindingEpoch!=basis.candidate.bindingEpoch ||
                ![unchanged.initialA.body isEqualToData:actual.body])
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            unchanged.completed=YES;
            ctx.retainedAfterCaretInputBytes-=unchanged.chargedBytes;
            unchanged.chargedBytes=0;unchanged.initialA=nil;
            if(ctx.ownerSelectionHandoff==unchanged)ctx.ownerSelectionHandoff=nil;
            CjguiOwnerPumpTicketNoteWork(ctx);
        }
        branch.result=actual;branch.settledSequence=sequence;
        ctx.activeCaretNavigation=nil;
        // The original selector now has its real installed B. Its current
        // collapsed caret starts painting here, including candidate restores
        // that do not pass through explicit install_b's blink reset.
        if(outcome==1)[overlay resetCaretBlink];
        fprintf(stderr,"CJGUI_CARET_PREFIX_COMMITTED generation=%llu sequence=%llu previous=%llu outcome=%u nonce=%llu owner=%lld binding=%llu proxy=%llu selection_revision=%llu source=%llu:%llu\n",
            (unsigned long long)generation,(unsigned long long)sequence,(unsigned long long)previous,outcome,
            (unsigned long long)nonce,(long long)ownerVersion,(unsigned long long)basis.candidate.bindingEpoch,
            (unsigned long long)proxyGeneration,(unsigned long long)selectionRevision,
            (unsigned long long)basis.candidate.sourceStartByte,(unsigned long long)basis.candidate.sourceEndByte);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiMaterializeAfterCaretInputAtHead(CJGuiInternalSession *ctx) {
    CJGuiInternalQueuedInteraction *head=ctx.pendingInteractions.firstObject;
    CjguiAfterCaretTextInput *input=head.afterCaretTextInput;
    if(!input) return YES;
    CjguiCaretInputBranch *branch=input.branch;
    if(CjguiOwnerHandoffPresentationPending(input.ownerHandoff) ||
        CjguiOwnerHandoffPresentationPending(branch.ownerHandoff))return NO;
    if(input.ownerHandoff && !input.ownerHandoff.valid) {
        CjguiRejectCaretInputBranch(ctx,branch,"owner_handoff_input_retired");return NO;
    }
    if(ctx.activeCaretNavigation || branch.settledSequence<input.previousSequence) return NO;
    if(!branch.valid || branch.settledSequence!=input.previousSequence ||
        !input.origin || input.kind!=2 || input.replacementRange.location!=NSNotFound) {
        CjguiRejectCaretInputBranch(ctx,branch,"implicit_prefix_origin_unavailable");return NO;
    }
    // A previous typed edit still owes its genuine owner ACK. Its range event
    // is ahead of this placeholder, never replayed or explained by a mirror.
    if(ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence) return NO;
    if(!CjguiCaretSnapshotMatchesActual(ctx,branch.result)) {
        CjguiRejectCaretInputBranch(ctx,branch,"accepted_prefix_selection_or_binding_changed");return NO;
    }
    [ctx.pendingInteractions removeObjectAtIndex:0];
    id invocation=[NSObject new];ctx.materializationInvocation=invocation;
    ctx.materializingAfterCaretInput=YES;ctx.materializingAfterCaretBranch=branch;
    @try {
        CjguiWithInputProduction(ctx, ^{
            [ctx.composableSceneOverlay.inputProxy insertText:input.payload replacementRange:NSMakeRange(NSNotFound,0)];
        });
    } @finally {
        ctx.materializationInvocation=nil;
        ctx.materializingAfterCaretInput=NO;ctx.materializingAfterCaretBranch=nil;
    }
    NSUInteger producedCount=CjguiMoveInputProductionToHead(ctx,invocation,nil);
    if(!producedCount) {
        // No TextKit mutation escaped a refused delegate. Retain this exact
        // payload with the other recovery inputs, then retire the prefix.
        [ctx.pendingInteractions insertObject:head atIndex:0];
        CjguiRejectCaretInputBranch(ctx,branch,"range_producer_refused_after_predecessor");return NO;
    }
    ctx.retainedAfterCaretInputBytes-=input.chargedBytes;
    fprintf(stderr,"CJGUI_CARET_INPUT_MATERIALIZED generation=%llu after=%llu native_range_tail=%llu events=%lu once=true\n",
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)input.previousSequence,
        (unsigned long long)ctx.installedRangeLocalTailSequence,(unsigned long)producedCount);
    return YES;
}
