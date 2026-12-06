// Validate and commit staged scenes and window background.

// Main-thread-only, opt-in first rejection facts; no guard or retry policy is
// changed. Each live generation has one latch, including failures in present.
static uint64_t gCjguiCandidateFailureGeneration[kCjguiSessionCapacity];
static uint64_t gCjguiCandidateFailureRequestSession[kCjguiSessionCapacity];
static uint64_t gCjguiCandidateFailureRequestGesture[kCjguiSessionCapacity];
static int64_t gCjguiCandidateFailureRequestGeneration[kCjguiSessionCapacity];
static uint64_t gCjguiCandidateFailureRequestCandidate[kCjguiSessionCapacity];
static uint64_t gCjguiCandidateFailureRequestTransfer[kCjguiSessionCapacity];
static uint64_t gCjguiFirstStaleSourceGeneration[kCjguiSessionCapacity];
static uint64_t gCjguiFirstStaleSourceRequest[kCjguiSessionCapacity];
static CjguiInternalRendererStatus CjguiCandidateFailure(CJGuiInternalSession *ctx,
    CjguiInternalRendererStatus status, const char *branch, uint64_t actual, uint64_t expected) {
    if (status==CJGUI_INTERNAL_RENDERER_SCENE_STALE && ctx && ctx.rendererSessionToken>0 &&
        ctx.rendererSessionToken<=kCjguiSessionCapacity && getenv("CJGUI_SOURCE_SCENE_STALE_TRACE")) {
        NSUInteger slot=(NSUInteger)ctx.rendererSessionToken-1;
        uint64_t request=atomic_load_explicit(&gCjguiSourceInstallRequest[slot],memory_order_acquire);
        if (request && (gCjguiFirstStaleSourceGeneration[slot]!=ctx.sessionGeneration ||
            gCjguiFirstStaleSourceRequest[slot]!=request)) {
            gCjguiFirstStaleSourceGeneration[slot]=ctx.sessionGeneration;
            gCjguiFirstStaleSourceRequest[slot]=request;
            fprintf(stderr,"CJGUI_SOURCE_FIRST_STALE mono_ns=%llu request=%llu session=%llu generation=%llu "
                "branch=%s actual=%llu expected=%llu scene=%llu candidate=%llu binding=%llu transfer=%llu "
                "host_pending=%d\n",(unsigned long long)CjguiOwnerTraceNanoseconds(),
                (unsigned long long)request,(unsigned long long)ctx.rendererSessionToken,
                (unsigned long long)ctx.sessionGeneration,branch,(unsigned long long)actual,
                (unsigned long long)expected,(unsigned long long)ctx.composableSceneVersion,
                (unsigned long long)ctx.stagedComposableSceneVersion,
                (unsigned long long)ctx.ownedTextSessionBindingEpoch,(unsigned long long)ctx.selectionTransferId,
                CjguiSourceInstallPending(ctx));
        }
    }
    if (!getenv("CJGUI_CANDIDATE_FIRST_FAILURE") || !ctx || ctx.rendererSessionToken == 0 ||
        ctx.rendererSessionToken > kCjguiSessionCapacity) return status;
    NSUInteger index = (NSUInteger)ctx.rendererSessionToken - 1;
    CJGuiInternalComposableSceneOverlay *edge = ctx.composableSceneOverlay;
    // Startup can use the ordinary generation latch. An in-flight edge request
    // gets its own first failure, so that earlier fact cannot hide its rejection.
    BOOL edgeRequest = edge.pointerCaptureActive && edge.dragEdgeScrollPhase != 0 &&
        edge.dragEdgeScrollRequestGeneration != 0;
    if (edgeRequest) {
        if (gCjguiCandidateFailureRequestSession[index] == ctx.sessionGeneration &&
            gCjguiCandidateFailureRequestGesture[index] == edge.pointerCaptureGestureEpoch &&
            gCjguiCandidateFailureRequestGeneration[index] == edge.dragEdgeScrollRequestGeneration &&
            gCjguiCandidateFailureRequestCandidate[index] == ctx.stagedComposableSceneVersion &&
            gCjguiCandidateFailureRequestTransfer[index] == ctx.selectionTransferId) return status;
        gCjguiCandidateFailureRequestSession[index] = ctx.sessionGeneration;
        gCjguiCandidateFailureRequestGesture[index] = edge.pointerCaptureGestureEpoch;
        gCjguiCandidateFailureRequestGeneration[index] = edge.dragEdgeScrollRequestGeneration;
        gCjguiCandidateFailureRequestCandidate[index] = ctx.stagedComposableSceneVersion;
        gCjguiCandidateFailureRequestTransfer[index] = ctx.selectionTransferId;
    } else {
        if (gCjguiCandidateFailureGeneration[index] == ctx.sessionGeneration) return status;
        gCjguiCandidateFailureGeneration[index] = ctx.sessionGeneration;
    }
    CjguiComposablePreparation *p = ctx.composablePreparation;
    CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
    uint64_t sourceMismatch=0;uint32_t sourceState=0;uint8_t sourceCancelled=0;
    if(c.candidateSceneTransfer) {
#define CJGUI_SOURCE_MISMATCH(bit, condition) do { if(!(condition)) sourceMismatch|=1ull<<(bit); } while(0)
        CJGUI_SOURCE_MISMATCH(0,CjguiCaretProjectionSourceIsCurrent(ctx,c));
        CJGUI_SOURCE_MISMATCH(1,!ctx.destroyed && c.overlay==edge && c.window==ctx.window && c.proxy==edge.inputProxy);
        CJGUI_SOURCE_MISMATCH(2,CjguiInputProxyIsFirstResponder(edge) || CjguiCommandContextMatchesCandidate(ctx,c));
        CJGUI_SOURCE_MISMATCH(3,!edge.inputProxy.hasMarkedText && !edge.compositionTerminalInFlight);
        CJGUI_SOURCE_MISMATCH(4,[c.proxy.textStorage isEqualToAttributedString:c.aBody]);
        CJGUI_SOURCE_MISMATCH(5,NSEqualRanges(c.proxy.selectedRange,c.aSelection));
        CJGUI_SOURCE_MISMATCH(6,ctx.installedRangeBasis==c.aInstalledRangeBasis);
        CJGUI_SOURCE_MISMATCH(7,ctx.installedRangeProxyGeneration==c.aProxyGeneration);
        CJGUI_SOURCE_MISMATCH(8,edge.installedRangeSelectionRevision==c.aSelectionRevision);
        CJGUI_SOURCE_MISMATCH(9,ctx.ownedTextSessionBindingEpoch==c.aOwnedTextSessionBindingEpoch);
        CJGUI_SOURCE_MISMATCH(10,(ctx.selectionReceiptOwnerVersion==c.bInputBasis.candidate.ownerVersion &&
            ctx.selectionReceiptOwnerRevision==c.ownerSelectionRevision) ||
            (c.ownerHandoff==ctx.ownerSelectionHandoff && c.ownerHandoff.transferId==c.transferId &&
             CjguiOwnerHandoffAuthorizesCandidateSource(ctx,c.bInputBasis.candidate.ownerVersion,c.ownerSelectionRevision)));
        CJGUI_SOURCE_MISMATCH(11,!c.sourceGestureEpoch || (edge.pointerCaptureActive &&
            edge.pointerCaptureGestureEpoch==c.sourceGestureEpoch));
        CJGUI_SOURCE_MISMATCH(12,CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&sourceState,&sourceCancelled));
        CJGUI_SOURCE_MISMATCH(13,sourceState==CJGUI_SELECTION_TRANSFER_PENDING && !sourceCancelled);
#undef CJGUI_SOURCE_MISMATCH
    }
    fprintf(stderr, "CJGUI_NATIVE_CANDIDATE_FIRST_FAILURE pid=%d session=%llu generation=%llu "
        "turn=%llu branch=%s status=%u actual=%llu expected=%llu scene=%llu candidate=%llu "
        "prepare=%llu cursor=%lu:%lu ready=%d gesture=%llu edge_phase=%u viewport_generation=%lld "
        "expected_offset=%lld installed=%llu proxy=%llu selection=%llu geometry=%lu nodes=%lu "
        "menu=%llu background=%llu:%d transfer=%llu capsule=%llu accepted_offset=%lld "
        "source_mismatch=%llu source_state=%u source_cancelled=%u source_proxy=%llu source_selection=%llu "
        "owner_version=%lld:%lld owner_revision=%lld:%lld source_gesture=%llu source_active=%d\n", getpid(), (unsigned long long)ctx.rendererSessionToken,
        (unsigned long long)ctx.sessionGeneration,
        (unsigned long long)CjguiOwnerTraceCurrentTurn(),
        branch, (unsigned)status, (unsigned long long)actual, (unsigned long long)expected,
        (unsigned long long)ctx.composableSceneVersion, (unsigned long long)ctx.stagedComposableSceneVersion,
        (unsigned long long)p.preparationId, (unsigned long)p.nodeCursor, (unsigned long)p.tileCursor, p.ready,
        (unsigned long long)edge.pointerCaptureGestureEpoch, edge.dragEdgeScrollPhase,
        (long long)edge.dragEdgeScrollRequestGeneration, (long long)edge.dragEdgeScrollExpectedOffset,
        (unsigned long long)ctx.selectionReceiptTransferId, (unsigned long long)ctx.installedRangeProxyGeneration,
        (unsigned long long)edge.installedRangeSelectionRevision,
        (unsigned long)ctx.stagedComposableGeometryIndices.count, (unsigned long)ctx.stagedComposableNodes.count,
        (unsigned long long)ctx.stagedComposableCommandMenuVersion,
        (unsigned long long)ctx.stagedWindowBackgroundVersion, ctx.hasStagedWindowBackground,
        (unsigned long long)ctx.selectionTransferId,
        (unsigned long long)ctx.selectionTransferCapsule.transferId,
        (long long)edge.dragEdgeScrollRequestAcceptedOffset,
        (unsigned long long)sourceMismatch,sourceState,sourceCancelled,
        (unsigned long long)c.aProxyGeneration,(unsigned long long)c.aSelectionRevision,
        (long long)ctx.selectionReceiptOwnerVersion,(long long)c.bInputBasis.candidate.ownerVersion,
        (long long)ctx.selectionReceiptOwnerRevision,(long long)c.ownerSelectionRevision,
        (unsigned long long)c.sourceGestureEpoch,edge.pointerCaptureActive);
    return status;
}

static CjguiInternalRendererStatus CjguiValidateModalReturn(CJGuiInternalSession *ctx,
    CjguiCandidateModalReturn *intent) {
    if (!intent) return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t *w = intent->words;
    if(w[9]==CjguiModalReturnDeferredInlineOwned) {
        CjguiModalExitInput *exit=ctx.modalExitInput;
        CJGuiInternalComposableSceneNode *old=exit.target;
        CJGuiInternalQueuedInteraction *origin=exit.interaction;
        BOOL dismissed=(exit.menuRequest && origin.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE) ||
            origin.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER ||
            (origin.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
             [origin.formText isEqualToString:@"shortcut:escape"]);
        if(!ctx || ctx.destroyed || !exit || !exit.dequeued || !exit.exits || exit.ready || !dismissed ||
            !exit.scope || w[0]!=exit.request || !w[15] || intent.generation!=exit.generation ||
            w[1]!=ctx.stagedComposableSceneVersion || w[2]!=ctx.composableSceneVersion ||
            w[3]!=exit.binding || w[4]!=old.node.nodeId || (int64_t)w[5]!=old.node.resourceId ||
            w[6]!=old.node.nodeKind || (int64_t)w[14]!=old.node.semanticIncarnation ||
            !CjguiModalExitSourceMatches(ctx,exit)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        for(CJGuiInternalComposableSceneNode *node in ctx.stagedComposableNodes)
            if(node.node.inputScope==exit.scope) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    BOOL focusOnly=w[9]>=2, textFocus=w[9]==3;
    if (!ctx || ctx.destroyed || !ctx.window || !ctx.composableSceneOverlay || w[9]>3 ||
        intent.generation != ctx.sessionGeneration || !w[0] || !w[15] ||
        w[1] != ctx.stagedComposableSceneVersion || w[2] != ctx.composableSceneVersion ||
        (focusOnly ? (w[7]!=UINT64_MAX || w[8]!=UINT64_MAX ||
            CjguiComposableNodeIsTextInput((uint32_t)w[6])!=textFocus) :
            (w[7] > w[8] || w[8] > UINT32_MAX ||
             (w[6] != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
              w[6] != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
              (w[9]!=1 || w[6]!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)))))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (w[9]==1 && (!ctx.ownedTextSessionEnabled || w[3] != ctx.ownedTextSessionBindingEpoch ||
        w[4] != ctx.ownedTextSessionNodeId || (int64_t)w[5] != ctx.ownedTextSessionResourceId ||
        w[6] != ctx.ownedTextSessionNodeKind)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    for (CJGuiInternalComposableSceneNode *node in ctx.stagedComposableNodes) {
        if (node.node.nodeId != w[4] || node.node.resourceId != (int64_t)w[5] ||
            node.node.nodeKind != w[6]) continue;
        if (!node.node.isInteractive || node.node.isReadOnly ||
            node.node.semanticIncarnation != (int64_t)w[14] ||
            ((!focusOnly || textFocus) && ![node.value isEqualToString:intent.body]) ||
            (!focusOnly && w[8] > intent.body.length) ||
            NSIsEmptyRect(NSIntersectionRect(CjguiComposableRect(node,ctx.composableSceneOverlay),
                CjguiComposableClipBounds(node)))) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(focusOnly)return CJGUI_INTERNAL_RENDERER_OK;
        NSRange range=CjguiComposedSelection(intent.body,(NSUInteger)w[7],(NSUInteger)w[8]);
        return range.location==w[7] && NSMaxRange(range)==w[8]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

CjguiInternalRendererStatus cjgui_internal_renderer_modal_exit_interaction(uint64_t session,uint64_t *identity) {
    if(!identity)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;*identity=0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiModalExitInput *exit=ctx.modalExitInput;
        if(exit.dequeued && exit.dequeueSerial==ctx.inputDequeueSerial)*identity=exit.identity;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
// 0=continue the same scope, 1=accepted exit / associate logical request,
// 2=named retirement, 3=confirmed atomic return, 4=confirmed writable owned return.
// 5 binds the published independent restore's prepared transfer to an accepted inline close.
CjguiInternalRendererStatus cjgui_internal_renderer_settle_modal_exit(uint64_t session,uint64_t identity,
    uint32_t decision,uint64_t request,const char *reason) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiModalExitInput *exit=ctx.modalExitInput;
        if(!exit || !identity || exit.identity!=identity || !exit.dequeued)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(decision==2) {CjguiTerminateModalExitInput(ctx,reason);return CJGUI_INTERNAL_RENDERER_OK;}
        if (exit.menuVisualSelection) {
            // The accepted action can decline before it requests an actual selection.
            // A generic decision closes that unbound dependency, never a bound restore.
            if (!exit.request && !exit.ready && (decision==0 || (decision==1 && !request))) {
                CjguiRetireContextMenuReturn(ctx,exit,reason);
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            if (decision==1) {
                if (!request || (exit.request && exit.request!=request) || exit.ready ||
                    !CjguiVisualContextMenuExitMatches(ctx,exit) ||
                    !CjguiModalExitSourceMatches(ctx,exit) || !CjguiVisualContextMenuInitialReceiptMatches(ctx,exit))
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                exit.request=request;exit.decided=YES;exit.exits=YES;
                CjguiOwnerPumpTicketNoteWork(ctx);
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            if (decision!=5) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CjguiSelectionTransferCapsule *candidate=ctx.selectionTransferCapsule;
            if (!request || candidate.transferId!=request ||
                (exit.inlineOwnedTransfer && (exit.inlineOwnedTransfer!=request ||
                    exit.menuSelectionTargetBasis!=candidate.bInputBasis)) ||
                !CjguiVisualContextMenuPreparedTransferMatches(ctx,exit,candidate))
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            exit.inlineOwnedTransfer=request;exit.menuSelectionTargetBasis=candidate.bInputBasis;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(decision==5) {
            CjguiCandidateModalReturn *fact=ctx.acceptedModalReturn;
            CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
            if(!request || (exit.inlineOwnedTransfer && exit.inlineOwnedTransfer!=request) ||
                c.transferId!=request || !CjguiModalExitOwnsAcceptedInlineClose(ctx,exit,fact) ||
                !CjguiInlineOwnedReturnCandidateMatches(ctx,fact,c) || c.bLayoutNode.inputScope==exit.scope)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            if(!exit.inlineOwnedTransfer && getenv("CJGUI_TRACE_IME_PUMP"))
                fprintf(stderr,"CJGUI_INLINE_MODAL_RETURN phase=transfer_associated exit=%llu close=%llu transfer=%llu scene=%llu focus_claimed=0\n",
                    (unsigned long long)identity,(unsigned long long)exit.request,(unsigned long long)request,
                    (unsigned long long)fact->words[1]);
            exit.inlineOwnedTransfer=request;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(decision==3 || decision==4) {
            CjguiCandidateModalReturn *fact=ctx.acceptedModalReturn;
            CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
            CJGuiInternalComposableSceneNode *target=[o activeFocusableNode];
            BOOL focusOnly=fact && fact->words[9]>=2;
            BOOL textClient=target && CjguiComposableNodeIsTextInput(target.node.nodeKind);
            BOOL inlineReturn=fact && fact->words[9]==CjguiModalReturnDeferredInlineOwned;
            BOOL writableReturn=NO;
            if(inlineReturn && decision==4 && request==exit.request) {
                CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
                CjguiInternalInstalledRangeCandidate b=basis.candidate;
                writableReturn=CjguiModalExitOwnsAcceptedInlineClose(ctx,exit,fact) &&
                    exit.inlineOwnedTransfer && basis.hasReceipt &&
                    basis.selectionTransferId==exit.inlineOwnedTransfer &&
                    ctx.selectionReceiptTransferId==exit.inlineOwnedTransfer &&
                    ctx.selectionReceiptOwnerRevision>=0 &&
                    ctx.selectionReceiptOwnerVersion==(int64_t)fact->words[10] &&
                    b.ownerVersion==(int64_t)fact->words[10] && b.contextEpoch==fact->words[11] &&
                    b.installedSceneVersion==fact->words[1] && b.windowInstanceToken==ctx.selectionPaintWindowToken &&
                    b.bindingEpoch==ctx.selectionReceiptBindingEpoch &&
                    basis.proxyGeneration==ctx.selectionReceiptProxyGeneration &&
                    basis.selectionRevision==ctx.selectionReceiptNativeRevision &&
                    target && target.node.inputScope!=exit.scope && target.node.isInteractive && !target.node.isReadOnly &&
                    (exit.menuRequest ? CjguiContextMenuRestoresOriginalSource(exit,b,target.node.nodeKind,basis.sourceUtf8)
                        : target.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) &&
                    target.node.nodeId==ctx.selectionReceiptFocusNodeId &&
                    target.node.resourceId==ctx.selectionReceiptFocusResourceId &&
                    target.node.semanticIncarnation==ctx.selectionReceiptFocusSemanticIncarnation &&
                    CjguiInstalledRangeBasisMatchesActual(ctx,o);
                textClient=writableReturn;
                if(getenv("CJGUI_TRACE_IME_PUMP"))
                    fprintf(stderr,"CJGUI_INLINE_MODAL_RETURN phase=owner_receipt exit=%llu close=%llu transfer=%llu ok=%d\n",
                        (unsigned long long)identity,(unsigned long long)request,
                        (unsigned long long)exit.inlineOwnedTransfer,writableReturn);
            }
            if(decision==4 && fact && fact->words[9]==1 && target.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
                CjguiInternalInstalledRangeCandidate b=basis.candidate;
                writableReturn=basis.hasReceipt && b.nodeId==fact->words[4] && b.resourceId==(int64_t)fact->words[5] &&
                    b.contextEpoch==fact->words[11] && b.ownerVersion==(int64_t)fact->words[10] &&
                    b.bindingEpoch==ctx.ownedTextSessionBindingEpoch && ctx.selectionReceiptTransferId==b.nonce &&
                    ctx.selectionReceiptOwnerVersion==(int64_t)fact->words[10] &&
                    CjguiInstalledRangeBasisMatchesActual(ctx,o);
            }
            if(!exit.exits || !request || exit.request!=request || !fact || !fact.installed ||
                fact.generation!=ctx.sessionGeneration || fact->words[0]!=request ||
                fact->words[3]!=exit.binding ||
                (decision==4 ? !writableReturn :
                    (inlineReturn || fact->words[1]!=ctx.composableSceneVersion || ctx.ownedTextSessionBindingEpoch!=exit.binding)) ||
                (CjguiInputProxyIsFirstResponder(o)!=textClient) || !target ||
                (!inlineReturn && (target.node.nodeId!=fact->words[4] || target.node.resourceId!=(int64_t)fact->words[5] ||
                target.node.nodeKind!=fact->words[6] || target.node.semanticIncarnation!=(int64_t)fact->words[14] ||
                (textClient && ![o.inputProxy.string isEqualToString:fact.body]) ||
                (!focusOnly && !NSEqualRanges(o.inputProxy.selectedRange,NSMakeRange(fact->words[7],fact->words[8]-fact->words[7])))))) {
                CjguiTerminateModalExitInput(ctx,"modal_exit_install_receipt_refused");return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            if (exit.menuRequest) {
                // The layer has returned to A. The menu command has not yet
                // produced its one authorized edit, so its keys stay frozen.
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            uint64_t charge=256+(textClient ? 2*(uint64_t)o.inputProxy.string.length : 0);
            uint64_t other=ctx.retainedAfterCaretInputBytes-exit.chargedBytes;
            if(charge>kCjguiAfterCaretByteCapacity || other>kCjguiAfterCaretByteCapacity-charge) {
                CjguiTerminateModalExitInput(ctx,"modal_exit_installed_source_capacity");return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.retainedAfterCaretInputBytes=other+charge;exit.chargedBytes=charge;
            exit.binding=ctx.ownedTextSessionBindingEpoch;
            exit.target=target;exit.proxy=o.inputProxy;exit.scope=target.node.inputScope;
            exit.body=textClient ? o.inputProxy.string : nil;exit.selection=o.inputProxy.selectedRange;exit.ready=YES;
            exit.expectsTextClient=textClient;exit.responder=ctx.window.firstResponder;
            exit.bodyGeneration=o.activeTextBodyGeneration;exit.proxyGeneration=ctx.installedRangeProxyGeneration;
            exit.selectionRevision=o.installedRangeSelectionRevision;
        } else {
            if(decision>1 || exit.ready || !CjguiModalExitSourceMatches(ctx,exit)) {
                CjguiTerminateModalExitInput(ctx,"modal_exit_original_scope_changed");return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            if(decision==0) {
                if (exit.menuRequest) {
                    CjguiRetireContextMenuReturn(ctx,exit,"context_menu_scope_continued");
                    return CJGUI_INTERNAL_RENDERER_OK;
                }
                exit.decided=YES;exit.ready=YES;
            } else {
                if(exit.request && request && exit.request!=request)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                exit.decided=YES;exit.exits=YES;if(request)exit.request=request;
            }
        }
        CjguiFinishUnusedModalExit(ctx,exit);CjguiOwnerPumpTicketNoteWork(ctx);return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_bind_context_menu_return_handoff(
    uint64_t session, uint64_t interactionId, uint64_t menuRequestId, uint64_t handoffId) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiModalExitInput *exit=ctx.modalExitInput;
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        CjguiCaretInputSnapshot *a=h.initialA;
        if (!interactionId || !menuRequestId || !handoffId || exit.identity!=interactionId ||
            exit.menuRequest!=menuRequestId || exit.menuVisualSelection ||
            !exit.dequeued || !exit.exits || exit.ready || exit.refusalReason ||
            exit.window!=ctx.window || !ctx.window.isKeyWindow || ctx.closeRequested ||
            h.identity!=handoffId || h.generation!=ctx.sessionGeneration || h.completed ||
            !CjguiOriginalKeyHasStructuralEdit(h) || ctx.caretInputBranch!=h.branch || !h.branch.valid ||
            a.candidate.nonce==exit.menuInitialTransfer || a.candidate.nonce!=ctx.selectionReceiptTransferId ||
            !CjguiContextMenuRestoresOriginalSource(exit,a.candidate,a.nodeKind,a.body) ||
            !CjguiCaretSnapshotMatchesActual(ctx,a)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSUInteger migrated=0;
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=queued.originalCommandKey;
            if (input.modalExit!=exit)continue;
            CjguiTraceContextMenuKey(ctx,queued,"bind_before");
            if (input.dependency==CjguiOriginalKeyModalExit && !input.phase && !input.refusalReason) {
                CjguiMoveContextMenuKeyToHandoff(input,h);
                migrated++;
            }
            CjguiTraceContextMenuKey(ctx,queued,"bind_after");
        }
        exit.menuHandoff=h;
        exit.menuSourceBody=nil;
        exit.proxy=nil;
        exit.body=nil;
        ctx.contextMenuHandoffReturn=exit;
        CjguiRetireModalExitMetadata(ctx,exit);
        CjguiOwnerPumpTicketNoteWork(ctx);
        if (getenv("CJGUI_KEY_ENTRY_TRACE"))
            fprintf(stderr,"CJGUI_CONTEXT_MENU_KEY phase=bound request=%llu exit=%llu handoff=%llu transfer_A=%llu owner=%lld:%lld migrated=%lu\n",
                (unsigned long long)menuRequestId,(unsigned long long)interactionId,(unsigned long long)handoffId,
                (unsigned long long)a.candidate.nonce,(long long)h.beforeVersion,(long long)h.afterVersion,
                (unsigned long)migrated);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_context_menu_return(
    uint64_t session, uint64_t interactionId, uint64_t menuRequestId, uint64_t installedTransferId,
    const char *reason) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiModalExitInput *exit=ctx.modalExitInput.menuRequest ? ctx.modalExitInput : ctx.contextMenuHandoffReturn;
        if (!interactionId || !menuRequestId || exit.identity!=interactionId || exit.menuRequest!=menuRequestId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (!installedTransferId) {
            CjguiRetireContextMenuReturn(ctx,exit,reason);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (exit.menuVisualSelection)
            return CjguiFinishVisualContextMenuSelection(ctx,exit,installedTransferId);
        // The existing history handoff already owns interpretation.
        if (exit!=ctx.contextMenuHandoffReturn || installedTransferId!=exit.menuConfirmedTransfer)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}


CjguiInternalRendererStatus cjgui_internal_renderer_stage_modal_return(uint64_t session,
    const uint64_t *request, const char *body) {
    if (!request || !body) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCandidateModalReturn *intent=[CjguiCandidateModalReturn new];
        memcpy(intent->words,request,sizeof(intent->words));
        intent.body=[NSString stringWithUTF8String:body]; intent.generation=ctx.sessionGeneration;
        if (!intent.body) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        CjguiInternalRendererStatus status=CjguiValidateModalReturn(ctx,intent);
        ctx.stagedModalReturn = status==CJGUI_INTERNAL_RENDERER_OK ? intent : nil;
        return status;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_modal_return_receipt(uint64_t session,
    uint64_t scene, uint64_t request, uint64_t *receipt) {
    if (!receipt) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(receipt,0,19*sizeof(uint64_t));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCandidateModalReturn *fact=ctx.acceptedModalReturn;
        if (!fact || fact->words[0]!=request || fact->words[1]!=scene ||
            fact.generation!=ctx.sessionGeneration) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // Immutable installation fact, not a query of the now possibly edited
        // proxy. A genuine first key may already be queued with this same scene.
        memcpy(receipt,fact->words,sizeof(fact->words)); receipt[16]=fact.installStatus;
        receipt[17]=fact.installed; receipt[18]=fact.generation;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static CjguiInternalRendererStatus CjguiCommitComposableSceneOnMain(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || !ctx.composableSceneOverlay || ctx.stagedComposableNodes.count == 0) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CjguiComposablePreparation *textSource=ctx.stagedNativeTextSourcePreparation;
    if (textSource.residentTextSource &&
        (!CjguiResidentTextSourceMatchesActual(ctx,textSource.residentTextSource) ||
         !CjguiResidentViewportInNodes(textSource.residentTextSource,ctx.stagedComposableNodes)))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if(textSource && (textSource.projectionVersion!=ctx.stagedComposableSceneVersion ||
        !CjguiPreparationNativeSourceMatches(ctx,textSource)))
        return CjguiCandidateFailure(ctx,CJGUI_INTERNAL_RENDERER_SCENE_STALE,
            "commit_preserved_text_source",textSource.bindingEpoch,ctx.ownedTextSessionBindingEpoch);
    if (ctx.stagedFrameResourceProof && !CjguiPreparedFrameProofMatches(ctx,
        ctx.stagedFrameResourceProof, ctx.stagedComposableNodes, ctx.stagedComposableSceneVersion))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    NSUInteger geometryCount = ctx.stagedComposableGeometryIndices.count;
    if (geometryCount > 0 && geometryCount != ctx.stagedComposableNodes.count) {
        if (getenv("CJGUI_TEXT_PREPARE_TRACE")) fprintf(stderr,
            "CJGUI_SCENE_COMMIT_REFUSED reason=geometry_count geometry=%lu nodes=%lu\n",
            (unsigned long)geometryCount, (unsigned long)ctx.stagedComposableNodes.count);
        return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            "commit_geometry_count", geometryCount, ctx.stagedComposableNodes.count);
    }
    // Old native clients that do not stage geometry explicitly get the identity
    // transform. A previous translated scene may not leak into their candidate.
    if (geometryCount == 0) {
        for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
            CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
            CjguiInternalRendererComposableGeometry identity = {0};
            CjguiInternalRendererComposableGeometry oldGeometry = node.geometry;
            if (memcmp(&oldGeometry, &identity, sizeof(identity)) == 0) continue;
            CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
            if (node == live) {
                node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                ctx.stagedComposableNodes[index] = node;
            }
            node.geometry = identity;
        }
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.stagedComposableNodes) {
        // Reused COW entries intentionally keep their original capture
        // version. Only a never-initialized slot is invalid; native FIFO
        // provenance comes from the committed session version below.
        if (node.node.projectionVersion == 0) {
            if (getenv("CJGUI_TEXT_PREPARE_TRACE")) fprintf(stderr,
                "CJGUI_SCENE_COMMIT_REFUSED reason=empty_projection node=%llu\n",
                (unsigned long long)node.node.nodeId);
            return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                "commit_empty_projection", node.node.nodeId, ctx.stagedComposableSceneVersion);
        }
    }
    CjguiInternalRendererStatus effectTopology = CjguiValidateEffectGroupTopology(ctx.stagedComposableNodes);
    if (effectTopology != CJGUI_INTERNAL_RENDERER_OK) return effectTopology;
    if (ctx.stagedComposableCommandMenuVersion != 0 &&
        (ctx.stagedComposableCommandMenuVersion != ctx.stagedComposableSceneVersion ||
         !CjguiComposableCommandMenuStagingIsComplete(ctx))) {
        if (getenv("CJGUI_TEXT_PREPARE_TRACE")) fprintf(stderr,
            "CJGUI_SCENE_COMMIT_REFUSED reason=menu_incomplete\n");
        return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            "commit_menu_incomplete", ctx.stagedComposableCommandMenuVersion, ctx.stagedComposableSceneVersion);
    }
    if (![ctx.transfers stagingIsCompleteForScene:ctx.stagedComposableSceneVersion]) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    // Text resources are prepared while admitting the immutable scene, never
    // from the Metal encoder.  This keeps AppKit text shaping out of the
    // frame-critical command-buffer path and lets the encoder only reuse a
    // committed texture.
    uint64_t resourceTurn = CjguiOwnerTraceCurrentTurn();
    uint64_t resourceSpan = CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, session,
        resourceTurn, ctx.stagedComposableSceneVersion, 0, ctx.sessionGeneration,
        CJGUI_OWNER_PHASE_NATIVE_SCENE_RESOURCES, 0);
    CjguiInternalRendererStatus textStatus = CjguiPrepareComposableTextResources(ctx);
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, resourceTurn,
        ctx.stagedComposableSceneVersion, 0, ctx.sessionGeneration,
        CJGUI_OWNER_PHASE_NATIVE_SCENE_RESOURCES, resourceSpan);
    if (textStatus != CJGUI_INTERNAL_RENDERER_OK) {
        if (getenv("CJGUI_TEXT_PREPARE_TRACE")) fprintf(stderr,
            "CJGUI_SCENE_COMMIT_REFUSED reason=text_resource status=%u\n", (unsigned)textStatus);
        return CjguiCandidateFailure(ctx, textStatus, "commit_text_resource", textStatus, CJGUI_INTERNAL_RENDERER_OK);
    }
    BOOL imageContentChanged = CjguiComposableImageContentChanged(ctx.composableNodes, ctx.stagedComposableNodes);
    uint64_t previousMenuFocusScope = CjguiComposableCommandMenuActiveFocusScope(ctx);
    BOOL menuProjectionChanged = NO;
    ctx.composableSceneVersion = ctx.stagedComposableSceneVersion;
    ctx.composableNodes = [ctx.stagedComposableNodes mutableCopy];
    [ctx.transfers acceptStagedDeclarations];
#ifdef CJGUI_INTERNAL_TESTING
    CjguiUpdateTestDataTransferRetentionPeaks(ctx);
#endif
    if (ctx.stagedComposableCommandMenuVersion == ctx.composableSceneVersion) {
        menuProjectionChanged = CjguiCommitStagedComposableCommandMenu(ctx);
    }
    // This is the only promotion boundary for image subscribers. Candidate
    // configure/set failures and present rollback keep the old committed
    // subscriptions intact, while the newly accepted scene replaces them
    // atomically before a later completion can wake this window.
    CjguiReconcileCommittedComposableImageSubscribers(ctx);
    // The candidate cycle ended: a transfer lease that the just-committed
    // scene did not take has no further use holding a texture.
    CjguiSettleComposableImageCandidateLeases(CjguiComposableImageDomainForSession(ctx), ctx, NO);
    CjguiPruneUnreferencedComposableTransferResources(CjguiComposableImageDomainForSession(ctx));
    CjguiPruneComposableImageTextureCache(CjguiComposableImageDomainForSession(ctx), NO);
    if (ctx.stagedFrameResourceProof) CjguiInstallPreparedFramePipelines(ctx.view, ctx.stagedFrameResourceProof);
    ctx.view.preparedFrameResourceProof = ctx.stagedFrameResourceProof;
    ctx.stagedFrameResourceProof = nil;
    ctx.view.composableNodes = [ctx.composableNodes copy];
    for(CJGuiInternalComposableSceneNode *n in ctx.composableNodes)CjguiTraceSingleLinePlacement(ctx,n,0);
    if (imageContentChanged) {
        ctx.view.readbackProbeCompleted = NO;
        ctx.view.readbackProbeColorMatched = NO;
        ctx.view.readbackProbeImageTag = [NSObject new];
    }
    // A readback is a first-frame rendering diagnostic, not normal editing
    // work. Scene updates still submit Metal commands, but do not force a
    // synchronous GPU readback after every keystroke or lightweight refresh.
    ctx.sharedOperationOverlay.hidden = YES;
    ctx.sharedEditingFormOverlay.hidden = YES;
    // The renderer may encode this candidate, but AppKit input/AX is still
    // owned by the prior accepted scene until present returns success. A
    // pre-commit encoder failure must not publish focus or AX notifications.
    uint64_t currentMenuFocusScope = CjguiComposableCommandMenuActiveFocusScope(ctx);
    if (ctx.window == NSApp.keyWindow &&
        (menuProjectionChanged || previousMenuFocusScope != currentMenuFocusScope)) {
        CjguiRebuildComposableCommandMenuForKeyWindow();
    }
    // Title ownership is the application-host configuration. A scene commit
    // may refresh business content but must not overwrite that declaration.
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableSceneCommitMicros += CjguiMonotonicMicros() - started;
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiStageWindowBackgroundOnMain(uint64_t sessionToken,
                                                                     uint64_t projectionVersion,
                                                                     uint32_t mode,
                                                                     uint32_t colorScheme) {
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session || session.destroyed || !session.window) {
        return session ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (projectionVersion == 0 || mode > CJGUI_INTERNAL_WINDOW_BACKGROUND_SYSTEM_CONTENT_AREA ||
        (colorScheme != 1 && colorScheme != 2)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    session.stagedWindowBackgroundVersion = projectionVersion;
    session.stagedWindowBackgroundMode = mode;
    session.stagedWindowBackgroundColorScheme = colorScheme;
    session.stagedWindowBackgroundRequestRevision = session.windowBackgroundRequestRevision +
        ((session.windowBackgroundRequestedMode != mode ||
          session.windowBackgroundColorScheme != colorScheme) ? 1u : 0u);
    session.hasStagedWindowBackground = YES;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_stage_window_background(uint64_t session, uint64_t projectionVersion,
                                                uint32_t mode, uint32_t colorScheme) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_BACKGROUND_STAGE, ^{
            status = CjguiStageWindowBackgroundOnMain(session, projectionVersion, mode, colorScheme);
        });
        return status;
    }
    return CjguiStageWindowBackgroundOnMain(session, projectionVersion, mode, colorScheme);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_window_background_snapshot(uint64_t session,
    CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot) {
    if (!outSnapshot) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outSnapshot, 0, sizeof(*outSnapshot));
    if (!CjguiIsMainThread()) return CjguiReadWindowBackgroundSnapshot(session, outSnapshot);
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiFillWindowBackgroundSnapshot(ctx, outSnapshot);
    CjguiPublishWindowBackgroundSnapshot(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus
CjguiPresentComposableSceneOnMain(uint64_t session, CjguiInternalRendererFrameObservation *outObservation) {
#ifdef CJGUI_INTERNAL_TESTING
    CJGuiInternalSession *candidate = CjguiLookupSession(session);
    if (candidate && candidate.testPendingComposableTicket != 0 &&
        !candidate.testResolvingComposableTicket) {
        if (outObservation) outObservation->ticketId = candidate.testPendingComposableTicket;
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    if (candidate && candidate.testHoldNextComposablePresent > 0) {
        if (!candidate.hasStagedWindowBackground ||
            candidate.stagedWindowBackgroundVersion != candidate.stagedComposableSceneVersion)
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        candidate.testHoldNextComposablePresent = 0;
        candidate.testNextComposableTicket += 1;
        candidate.testPendingComposableTicket = candidate.testNextComposableTicket;
        CjguiInternalRendererPresentReceipt receipt = {0};
        receipt.ticketId = candidate.testPendingComposableTicket;
        receipt.projectionVersion = candidate.stagedComposableSceneVersion;
        receipt.decision = CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_PENDING;
        candidate.testPendingComposableReceipt = receipt;
        if (outObservation) outObservation->ticketId = receipt.ticketId;
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    if (candidate && candidate.forcedComposablePresentFailures > 0) {
        candidate.forcedComposablePresentFailures -= 1;
        // The Cangjie caller will keep its accepted scene on this error.  The
        // staged image setters may already have registered candidate demand,
        // so restore requesters/subscribers from that accepted native scene
        // before returning the test seam's forced rejection.
        CjguiRestoreAcceptedComposableImageDemand(candidate);
        candidate.stagedModalReturn=nil;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#endif
    CJGuiInternalSession *beforeCommit = CjguiLookupSession(session);
    // A reentrant AppKit turn must leave the active publication in custody
    // of the staged nodes and drawable. It can retry after that turn.
    if (beforeCommit.publishingCommandSourceItems) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (beforeCommit.closeRequested || beforeCommit.destroyed)
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    if (!beforeCommit || !beforeCommit.hasStagedWindowBackground ||
        beforeCommit.stagedWindowBackgroundVersion != beforeCommit.stagedComposableSceneVersion) {
        return CjguiCandidateFailure(beforeCommit, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            "present_background_basis", beforeCommit.stagedWindowBackgroundVersion,
            beforeCommit.stagedComposableSceneVersion);
    }
    CjguiInternalRendererStatus returnStatus=CjguiValidateModalReturn(beforeCommit,beforeCommit.stagedModalReturn);
    if (returnStatus!=CJGUI_INTERNAL_RENDERER_OK) {
        beforeCommit.stagedModalReturn=nil;
        return returnStatus;
    }
    CjguiPreparedFrameResourceProof *stagedDrawableProof=beforeCommit.stagedFrameResourceProof;
    if (stagedDrawableProof.requiresDrawableLease) {
        CjguiProbeResizeBeforeDrawablePresent(beforeCommit, stagedDrawableProof);
        if (!CjguiStagedDrawableLeaseIsCurrent(beforeCommit, stagedDrawableProof)) {
            CjguiTraceDrawableResizeRefusal(beforeCommit, stagedDrawableProof);
            return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
        }
    }
    BOOL hasPreparedSelection=beforeCommit.selectionTransferCapsule.candidateSceneTransfer &&
        beforeCommit.selectionTransferCapsule.candidateInstallReady &&
        CjguiCandidateSelectionSourceReadbackMatches(beforeCommit,beforeCommit.selectionTransferCapsule);
    if (beforeCommit.selectionPaintTransferId && !hasPreparedSelection &&
        (beforeCommit.selectionPaintOwnerRevision < 0 ||
         beforeCommit.selectionPaintStagedScene != beforeCommit.stagedComposableSceneVersion)) {
        return CjguiCandidateFailure(beforeCommit,CJGUI_INTERNAL_RENDERER_SCENE_STALE,
            "present_selection_paint_basis",beforeCommit.selectionPaintStagedScene,
            beforeCommit.stagedComposableSceneVersion);
    }
    CjguiSelectionTransferCapsule *sceneTransfer=beforeCommit.selectionTransferCapsule;
    if (sceneTransfer && sceneTransfer.candidateSceneTransfer) {
        if (!sceneTransfer.candidateInstallReady)
            return CjguiCandidateFailure(beforeCommit,CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                "present_candidate_not_ready",0,1);
        if (beforeCommit.stagedComposableSceneVersion!=sceneTransfer.bSceneVersion)
            return CjguiCandidateFailure(beforeCommit,CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                "present_candidate_scene",beforeCommit.stagedComposableSceneVersion,sceneTransfer.bSceneVersion);
        if (!CjguiCandidateSelectionSourceReadbackMatches(beforeCommit,sceneTransfer))
            return CjguiCandidateFailure(beforeCommit,CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                "present_candidate_source",sceneTransfer.transferId,0);
    } else { sceneTransfer=nil; }
    CjguiPresentInputDisposition inputDisposition=
        CjguiPresentInputDispositionForProjectionOnMain(beforeCommit,sceneTransfer,stagedDrawableProof);
    if (inputDisposition==CjguiPresentDispatchOriginalA)
        return CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING;
    if (inputDisposition==CjguiPresentConflictedInput)
        return CjguiCandidateFailure(beforeCommit,CJGUI_INTERNAL_RENDERER_SCENE_STALE,
            "present_input_conflict",inputDisposition,CjguiPresentSuccessorWaitingThisB);
    CjguiPreparedFrameResourceProof *previousFrameResourceProof = beforeCommit.view.preparedFrameResourceProof;
    NSArray<CJGuiInternalComposableSceneNode *> *previousNodes = [beforeCommit.composableNodes copy];
    uint64_t previousSceneVersion = beforeCommit.composableSceneVersion;
    CjguiTransferDeclarations *previousTransfers = [beforeCommit.transfers snapshotAcceptedDeclarations];
    NSArray<CJGuiInternalComposableCommandMenuItem *> *previousCommandMenuItems =
        [beforeCommit.composableCommandMenuItems copy];
    uint64_t previousCommandMenuVersion = beforeCommit.composableCommandMenuVersion;
    BOOL previousLayerOpaque = beforeCommit.view.metalLayer.opaque;
    uint64_t previousBackgroundSceneVersion = beforeCommit.windowBackgroundAcceptedSceneVersion;
    uint32_t previousBackgroundRequestedMode = beforeCommit.windowBackgroundRequestedMode;
    uint32_t previousBackgroundColorScheme = beforeCommit.windowBackgroundColorScheme;
    uint32_t previousBackgroundFallbackReason = beforeCommit.windowBackgroundFallbackReason;
    uint32_t previousBackgroundCompletion = beforeCommit.windowBackgroundCompletion;
    uint64_t previousBackgroundSubmittedFrameIndex = beforeCommit.windowBackgroundSubmittedFrameIndex;
    uint64_t previousBackgroundSubmittedRequestRevision = beforeCommit.windowBackgroundSubmittedRequestRevision;
    uint64_t presentTurn = CjguiOwnerTraceCurrentTurn();
    uint64_t commitSpan = CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, session,
        presentTurn, beforeCommit.stagedComposableSceneVersion, 0, beforeCommit.sessionGeneration,
        CJGUI_OWNER_PHASE_NATIVE_SCENE_COMMIT, 0);
    beforeCommit.publishingCommandSourceItems=previousCommandMenuItems ?: @[];
    beforeCommit.publishingCommandSourceScene=previousSceneVersion;
    CjguiInternalRendererStatus committed = CjguiCommitComposableSceneOnMain(session);
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, presentTurn,
        beforeCommit.stagedComposableSceneVersion, 0, beforeCommit.sessionGeneration,
        CJGUI_OWNER_PHASE_NATIVE_SCENE_COMMIT, commitSpan);
    if (committed != CJGUI_INTERNAL_RENDERER_OK) {
        beforeCommit.stagedModalReturn=nil;
        beforeCommit.publishingCommandSourceItems=nil;beforeCommit.publishingCommandSourceScene=0;
        // The rejection left partially prepared candidate resources installed
        // on staged-only nodes. Release those holds now, not at the next
        // configure/close; the accepted scene keeps working and the original
        // status is returned unchanged.
        CjguiReleaseFailedCandidateTextResources(CjguiLookupSession(session));
        CjguiReleaseFailedCandidateEffectTargets(CjguiLookupSession(session));
        return committed;
    }
    CJGuiInternalSession *candidateSession = CjguiLookupSession(session);
    uint32_t candidateMode = candidateSession.stagedWindowBackgroundMode;
    uint32_t candidateColorScheme = candidateSession.stagedWindowBackgroundColorScheme;
    uint32_t candidateActualMode = 0;
    uint32_t candidateFallbackReason = 0;
    BOOL hostPrepared = CjguiApplyWindowBackground(candidateSession, candidateMode, candidateColorScheme,
                                                    &candidateActualMode, &candidateFallbackReason);
    CjguiInternalRendererClearColor clear = candidateActualMode == 1
        ? (CjguiInternalRendererClearColor){ 0.0, 0.0, 0.0, 0.0 }
        : candidateColorScheme == 1
            ? (CjguiInternalRendererClearColor){ 0.94, 0.95, 0.97, 1.0 }
            : (CjguiInternalRendererClearColor){ 0.08, 0.16, 0.20, 1.0 };
    BOOL selectionCommitRight=NO;
    const char *selectionCommitFailure = "present_selection_source_readback";
    uint64_t selectionCommitActual = 0, selectionCommitExpected = 1;
    if (sceneTransfer && hostPrepared && CjguiCandidateSelectionSourceReadbackMatches(candidateSession,sceneTransfer)) {
        CJGuiInternalComposableSceneNode *target=nil;
        for (CJGuiInternalComposableSceneNode *node in candidateSession.composableNodes) {
            if (node.node.nodeId==sceneTransfer.bNodeId && node.node.resourceId==sceneTransfer.bResourceId &&
                node.node.nodeKind==sceneTransfer.bNodeKind && node.node.projectionVersion==sceneTransfer.bProjectionVersion &&
                [node.value isEqualToString:sceneTransfer.bBody]) { target=node; break; }
        }
        if (target) {
            target.textSelectionRects=sceneTransfer.candidateSelectionRects;
            target.textSelectionTransferId=sceneTransfer.transferId;
            if (!target.textCaretIsDeclared) target.textCaretRect=sceneTransfer.candidateSelectionCaret;
            CjguiInternalRendererStatus finalizing =
                CjguiSelectionTransferBeginFinalizingWithPrecheck(session,sceneTransfer.transferId,NO);
            selectionCommitRight=finalizing==CJGUI_INTERNAL_RENDERER_OK;
            selectionCommitFailure="present_selection_begin_finalizing";
            selectionCommitActual=finalizing;selectionCommitExpected=CJGUI_INTERNAL_RENDERER_OK;
        } else {
            selectionCommitFailure="present_selection_target";
            selectionCommitActual=0;selectionCommitExpected=sceneTransfer.bNodeId;
        }
    }
    uint64_t frameSpan = CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, session,
        presentTurn, candidateSession.stagedComposableSceneVersion, 0, candidateSession.sessionGeneration,
        CJGUI_OWNER_PHASE_NATIVE_FRAME_PRESENT, 0);
    candidateSession.selectionPaintPublishingScene = (candidateSession.selectionPaintTransferId || sceneTransfer)
        ? candidateSession.composableSceneVersion : 0;
    candidateSession.composableScenePublishInProgress=YES;
    CjguiInternalRendererStatus status = hostPrepared && (!sceneTransfer || selectionCommitRight)
        ? cjgui_internal_renderer_present_clear(session, &clear, outObservation)
        : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    candidateSession.selectionPaintPublishingScene = 0;
    candidateSession.composableScenePublishInProgress=NO;
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, presentTurn,
        candidateSession.stagedComposableSceneVersion, 0, candidateSession.sessionGeneration,
        CJGUI_OWNER_PHASE_NATIVE_FRAME_PRESENT, frameSpan);
    if (status != CJGUI_INTERNAL_RENDERER_OK && status != CJGUI_INTERNAL_RENDERER_READBACK_FAILED)
        CjguiCandidateFailure(candidateSession, status, !hostPrepared ? "present_host_background" :
            sceneTransfer && !selectionCommitRight ? selectionCommitFailure : "present_frame",
            sceneTransfer && hostPrepared && !selectionCommitRight ? selectionCommitActual : status,
            sceneTransfer && hostPrepared && !selectionCommitRight ? selectionCommitExpected : CJGUI_INTERNAL_RENDERER_OK);
    BOOL accepted = status == CJGUI_INTERNAL_RENDERER_OK || status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED;
    candidateSession.publishingCommandSourceItems=nil;candidateSession.publishingCommandSourceScene=0;
    if (accepted) {
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (ctx && !ctx.destroyed) {
            if (sceneTransfer) {
                CjguiMovePreparedSelectionTransfer(ctx,sceneTransfer,sceneTransfer.preparedOverlay);
                CJGuiInternalComposableSceneNode *target=nil;
                // swap leaves A's index in prepared; locate B by its frozen ID.
                for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
                    if (node.node.nodeId==sceneTransfer.bNodeId) { target=node; break; }
                }
                CjguiPublishSelectionTransferReceipt(ctx,sceneTransfer,target);
                ctx.selectionPaintTransferId=0;
                ctx.selectionPaintOwnerRevision=sceneTransfer.ownerSelectionRevision;
                ctx.selectionReceiptOwnerRevision=sceneTransfer.ownerSelectionRevision;
                ctx.candidateSelectionReceipt=sceneTransfer.candidateReceipt;
                CjguiCommitPresentedSelectionTransfer(session, sceneTransfer.candidateReceipt);
                CjguiRecordOwnerHandoffInstalledCommit(ctx,sceneTransfer);
                CjguiRecordCaretProjectionInstalledCommit(ctx,sceneTransfer);
                CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
                o.installedSourceSelectionGeometryTransferId=sceneTransfer.transferId;
                // These immutable candidate nodes/layouts were just encoded
                // and submitted. Associate that frame with its now actual B
                // receipt, never with A's still-live receipt during encoding.
                CjguiTraceSelectionDrawEncodedIfMatching(ctx,ctx.view,ctx.view.frameIndex);
                CjguiTraceAcceptedTextSurfaceEncoded(ctx,ctx.view,ctx.view.frameIndex);
                if (sceneTransfer.sourceGestureEpoch && o.pointerCaptureActive &&
                    o.pointerCaptureGestureEpoch==sceneTransfer.sourceGestureEpoch) {
                    o.pointerCaptureNodeId=sceneTransfer.bNodeId; o.pointerCaptureResourceId=sceneTransfer.bResourceId;
                    o.pointerCaptureNodeKind=sceneTransfer.bNodeKind; o.pointerCaptureHasContinued=YES;
                    o.pointerCaptureContinuation=nil;
                    o.dragEdgeScrollNodeId=sceneTransfer.bNodeId; o.dragEdgeScrollResourceId=sceneTransfer.bResourceId;
                    o.dragEdgeScrollNodeKind=sceneTransfer.bNodeKind;
                }
            }
            // Only a successfully submitted coherent candidate retires the
            // obligation. Rejection/pending keeps both the fence and old frame.
            ctx.selectionPaintTransferId = 0;
            ctx.selectionPaintStagedScene = 0;
            uint64_t inputSpan = CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, session,
                presentTurn, ctx.composableSceneVersion, 0, ctx.sessionGeneration,
                CJGUI_OWNER_PHASE_NATIVE_INPUT_PUBLICATION, 0);
            CjguiCandidateCaretProjection *caret=ctx.stagedCaretProjection;
            if (caret) {
                NSRect local=caret.rect;
                ctx.composableSceneOverlay.hasDeclaredInputCaret=caret.present;
                ctx.composableSceneOverlay.declaredInputCaretNodeId=caret.nodeId;
                ctx.composableSceneOverlay.declaredInputCaretRect=local;
            }
            // Source custody is published with this successful Present, before
            // missing-paint focus reconciliation. A failed Present never changes it.
            CjguiComposablePreparation *sourcePreparation=ctx.stagedNativeTextSourcePreparation;
            ctx.residentTextSource=sourcePreparation.residentTextSource;
            if (ctx.residentTextSource &&
                (!CjguiResidentTextSourceMatchesActual(ctx,ctx.residentTextSource) ||
                 !CjguiResidentViewportInNodes(ctx.residentTextSource,ctx.view.composableNodes)))
                ctx.residentTextSource=nil;
            [ctx.composableSceneOverlay setNodesFromProjection:ctx.view.composableNodes];
            CjguiCandidateModalReturn *modalReturn=ctx.stagedModalReturn;
            if (modalReturn) {
                uint32_t start=0,end=0; uint64_t *w=modalReturn->words;
                if(w[9]==CjguiModalReturnDeferredInlineOwned) {
                    modalReturn.installed=YES;
                    modalReturn.installStatus=CJGUI_INTERNAL_RENDERER_OK;
                    if (getenv("CJGUI_TRACE_IME_PUMP"))
                        fprintf(stderr,"CJGUI_INLINE_MODAL_RETURN phase=scope_closed close=%llu scene=%llu focus_claimed=0\n",
                            (unsigned long long)w[0],(unsigned long long)w[1]);
                } else {
                    BOOL focused=[ctx.composableSceneOverlay focusCommittedNodeId:w[4]];
                    BOOL focusOnly=w[9]>=2;
                    modalReturn.installStatus=focused ? (focusOnly ? CJGUI_INTERNAL_RENDERER_OK : CjguiRestoreComposableSelectionOnMain(session,w[4],
                        (int64_t)w[5],(uint32_t)w[6],w[1],modalReturn.body.UTF8String,
                        (uint32_t)w[7],(uint32_t)w[8],YES,&start,&end)) : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    modalReturn.installed=modalReturn.installStatus==CJGUI_INTERNAL_RENDERER_OK &&
                        (focusOnly ? (ctx.composableSceneOverlay.activeNodeId==w[4] &&
                            CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay)==(w[9]==3)) :
                            (CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) && start==w[7] && end==w[8]));
                    if (!modalReturn.installed && modalReturn.installStatus==CJGUI_INTERNAL_RENDERER_OK)
                        modalReturn.installStatus=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    if (!modalReturn.installed) [ctx.window makeFirstResponder:nil];
                }
                ctx.acceptedModalReturn=modalReturn; ctx.stagedModalReturn=nil;
                if (getenv("CJGUI_TRACE_IME_PUMP")) fprintf(stderr,
                    "CJGUI_MODAL_RETURN_COMMIT request=%llu scene=%llu node=%llu range=%u:%u status=%u host=%d\n",
                    (unsigned long long)w[0],(unsigned long long)w[1],(unsigned long long)w[4],
                    start,end,modalReturn.installStatus,modalReturn.installed);
            }
            if (sceneTransfer) CjguiAssociateCommittedCaretOrigin(ctx,caret,sceneTransfer);
            ctx.acceptedCaretProjection=caret;
            CjguiPublishAcceptedCaretValue(ctx);
            ctx.stagedNativeTextSourcePreparation=nil;
            if (sceneTransfer.sourceGestureEpoch && ctx.composableSceneOverlay.pointerCaptureActive &&
                ctx.composableSceneOverlay.pointerCaptureGestureEpoch==sceneTransfer.sourceGestureEpoch) {
                CJGuiInternalComposableSceneNode *focus=[ctx.composableSceneOverlay capturedPointerNode];
                if (focus) [ctx.composableSceneOverlay armDragEdgeScrollForNode:focus
                    atPoint:NSMakePoint(ctx.composableSceneOverlay.pointerCaptureX,ctx.composableSceneOverlay.pointerCaptureY)
                    source:CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE residenceDeadline:sceneTransfer.residenceDeadlineMicros];
                if(focus && CjguiFrameCadenceEnabled()) {
                    CjguiFrameCadenceRecord r=CjguiFrameCadenceSnapshot(ctx,ctx.view.frameIndex);
                    r.dueMicros=sceneTransfer.residenceDeadlineMicros;
                    r.auxiliary=ctx.composableSceneOverlay.dragEdgeScrollDeadlineMicros;
                    CjguiFrameCadenceStore(r,"candidate_ready",0,NO);
                }
            }
            if (ctx.diagnosticOverlay && !ctx.diagnosticOverlay.hidden)
                [ctx.diagnosticOverlay setNeedsDisplay:YES];
            ctx.windowBackgroundAcceptedSceneVersion = ctx.composableSceneVersion;
            ctx.windowBackgroundRequestedMode = candidateMode;
            ctx.windowBackgroundColorScheme = candidateColorScheme;
            ctx.windowBackgroundRequestRevision = ctx.stagedWindowBackgroundRequestRevision;
            ctx.windowBackgroundActualMode = candidateActualMode;
            ctx.windowBackgroundFallbackReason = candidateFallbackReason;
            ctx.windowBackgroundCompletion = 0;
            ctx.windowBackgroundSubmittedFrameIndex = ctx.view.frameIndex;
            ctx.windowBackgroundSubmittedRequestRevision = ctx.windowBackgroundRequestRevision;
            ctx.hasStagedWindowBackground = NO;
            ctx.windowBackgroundObservationRevision += 1;
            CjguiPublishWindowBackgroundSnapshot(ctx);
            CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, presentTurn,
                ctx.composableSceneVersion, 0, ctx.sessionGeneration,
                CJGUI_OWNER_PHASE_NATIVE_INPUT_PUBLICATION, inputSpan);
        }
    }
    if (!accepted && sceneTransfer && selectionCommitRight) {
        CjguiAbortPresentedSelectionTransfer(session);
    }
    // A missing drawable/encoder means there was no usable replacement
    // frame. Restore the old native input and overlay snapshot before the
    // caller retries; otherwise Cangjie would honestly retain the old scene
    // while AppKit had already started dispatching the staged one.
    if (status != CJGUI_INTERNAL_RENDERER_OK && status != CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (ctx && !ctx.destroyed) {
            uint32_t restoredActual = 0;
            uint32_t restoredReason = 0;
            (void)CjguiApplyWindowBackground(ctx, previousBackgroundRequestedMode,
                                             previousBackgroundColorScheme,
                                             &restoredActual, &restoredReason);
            if (ctx.view.metalLayer.opaque != previousLayerOpaque)
                ctx.view.metalLayer.opaque = previousLayerOpaque;
            ctx.stagedModalReturn=nil;
            ctx.windowBackgroundAcceptedSceneVersion = previousBackgroundSceneVersion;
            ctx.windowBackgroundRequestedMode = previousBackgroundRequestedMode;
            ctx.windowBackgroundColorScheme = previousBackgroundColorScheme;
            ctx.windowBackgroundActualMode = restoredActual;
            ctx.windowBackgroundFallbackReason = restoredReason;
            ctx.windowBackgroundCompletion = previousBackgroundCompletion;
            ctx.windowBackgroundSubmittedFrameIndex = previousBackgroundSubmittedFrameIndex;
            ctx.windowBackgroundSubmittedRequestRevision = previousBackgroundSubmittedRequestRevision;
            ctx.windowBackgroundObservationRevision += 1;
            CjguiPublishWindowBackgroundSnapshot(ctx);
            ctx.composableSceneVersion = previousSceneVersion;
            ctx.composableNodes = [previousNodes mutableCopy] ?: [NSMutableArray array];
            [ctx.transfers restoreAcceptedDeclarations:previousTransfers];
            ctx.composableCommandMenuItems = [previousCommandMenuItems mutableCopy] ?: [NSMutableArray array];
            ctx.composableCommandMenuVersion = previousCommandMenuVersion;
            ctx.view.preparedFrameResourceProof = previousFrameResourceProof;
            if (previousFrameResourceProof) CjguiInstallPreparedFramePipelines(ctx.view, previousFrameResourceProof);
            ctx.view.composableNodes = [ctx.composableNodes copy];
            for(CJGuiInternalComposableSceneNode *n in ctx.composableNodes)CjguiTraceSingleLinePlacement(ctx,n,0);
            // AppKit input and AX never observed the rejected candidate. Their
            // accepted graph and focus are already the correct old snapshot.
            if (ctx.window == NSApp.keyWindow) CjguiRebuildComposableCommandMenuForKeyWindow();
            // Commit happened before the Metal presentation verdict. Restore
            // the prior committed subscriber set together with the old scene;
            // a rejected replacement must never receive a completion epoch.
            CjguiReconcileCommittedComposableImageSubscribers(ctx);
            // The committed scene was rolled back to the previous one, so the
            // staged candidate's derived text holds are now candidate-unique
            // the same way a commit rejection leaves them. Release them here
            // too; the shared-texture safety property is identical.
            CjguiReleaseFailedCandidateTextResources(ctx);
            CjguiReleaseFailedCandidateEffectTargets(ctx);
        }
    }
    return status;
}
