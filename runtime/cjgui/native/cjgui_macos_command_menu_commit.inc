// ---- ABI: generic composable command menu ----

static BOOL CjguiComposableCommandMenuStagingIsComplete(CJGuiInternalSession *ctx) {
    if (!ctx || ctx.stagedComposableCommandMenuVersion == 0) return NO;
    for (CJGuiInternalComposableCommandMenuItem *item in ctx.stagedComposableCommandMenuItems) {
        if (item.commandId.length == 0 || item.title.length == 0) return NO;
    }
    return YES;
}

static BOOL CjguiComposableCommandMenuItemsEqual(
    NSArray<CJGuiInternalComposableCommandMenuItem *> *left,
    NSArray<CJGuiInternalComposableCommandMenuItem *> *right) {
    if (left.count != right.count) return NO;
    for (NSUInteger index = 0; index < left.count; index++) {
        CJGuiInternalComposableCommandMenuItem *a = left[index];
        CJGuiInternalComposableCommandMenuItem *b = right[index];
        if (![a.commandId isEqualToString:b.commandId] || ![a.title isEqualToString:b.title] ||
            ![a.menuGroup isEqualToString:b.menuGroup] || ![a.shortcut isEqualToString:b.shortcut] ||
            a.menuSection != b.menuSection || a.focusScope != b.focusScope || a.enabled != b.enabled ||
            a.checked != b.checked || a.presentationOnly != b.presentationOnly ||
            a.completionPolicy!=b.completionPolicy || a.declarationToken!=b.declarationToken ||
            a.targetNodeId!=b.targetNodeId || a.targetResourceId!=b.targetResourceId ||
            a.targetNodeKind!=b.targetNodeKind) {
            return NO;
        }
    }
    return YES;
}

static uint64_t CjguiComposableCommandMenuActiveFocusScope(CJGuiInternalSession *ctx) {
    CJGuiInternalComposableSceneNode *active = [ctx.composableSceneOverlay activeFocusableNode];
    return active ? active.node.inputScope : 0;
}

static BOOL CjguiCommitStagedComposableCommandMenu(CJGuiInternalSession *ctx) {
    BOOL changed = !CjguiComposableCommandMenuItemsEqual(
        ctx.composableCommandMenuItems, ctx.stagedComposableCommandMenuItems);
    ctx.composableCommandMenuItems = [ctx.stagedComposableCommandMenuItems mutableCopy] ?: [NSMutableArray array];
    ctx.composableCommandMenuVersion = ctx.stagedComposableCommandMenuVersion;
    return changed;
}

static CjguiInternalRendererStatus CjguiConfigureComposableCommandMenuOnMain(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount) {
    if (projectionVersion == 0 || itemCount > 128) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSMutableArray<CJGuiInternalComposableCommandMenuItem *> *staged =
        [NSMutableArray arrayWithCapacity:itemCount];
    for (uint32_t index = 0; index < itemCount; index++) {
        CJGuiInternalComposableCommandMenuItem *item = [[CJGuiInternalComposableCommandMenuItem alloc] init];
        if (!item) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        item.commandId = @""; item.title = @""; item.menuGroup = @""; item.shortcut = @"";
        item.menuSection = 0; item.enabled = NO; item.checked = NO;
        [staged addObject:item];
    }
    ctx.stagedComposableCommandMenuItems = staged;
    ctx.stagedComposableCommandMenuVersion = projectionVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_command_menu(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_CONFIGURE, ^{
            status = CjguiConfigureComposableCommandMenuOnMain(session, projectionVersion, itemCount);
        });
        return status;
    }
    return CjguiConfigureComposableCommandMenuOnMain(session, projectionVersion, itemCount);
}

static CjguiInternalRendererStatus CjguiSetComposableCommandMenuItemOnMain(
    uint64_t session, uint32_t itemIndex, const char *commandId, const char *title,
    const char *menuGroup, const char *shortcut, uint32_t menuSection, uint64_t focusScope, uint8_t enabled,
    uint8_t checked, uint8_t presentationOnly) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.destroyed || itemIndex >= ctx.stagedComposableCommandMenuItems.count || !commandId || !title ||
        !menuGroup || !shortcut || ctx.stagedComposableCommandMenuVersion == 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *nativeCommandId = [NSString stringWithUTF8String:commandId];
    NSString *nativeTitle = [NSString stringWithUTF8String:title];
    NSString *nativeMenuGroup = [NSString stringWithUTF8String:menuGroup];
    NSString *nativeShortcut = [NSString stringWithUTF8String:shortcut];
    if (nativeCommandId.length == 0 || nativeTitle.length == 0 || !nativeMenuGroup || !nativeShortcut) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableCommandMenuItem *item = ctx.stagedComposableCommandMenuItems[itemIndex];
    item.commandId = nativeCommandId;
    item.title = nativeTitle;
    item.menuGroup = nativeMenuGroup;
    item.shortcut = nativeShortcut;
    item.menuSection = menuSection;
    item.focusScope = focusScope;
    item.enabled = enabled != 0;
    item.checked = checked != 0;
    item.presentationOnly = presentationOnly != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_command_menu_item(
    uint64_t session, uint32_t itemIndex, const char *commandId, const char *title,
    const char *menuGroup, const char *shortcut, uint32_t menuSection, uint64_t focusScope, uint8_t enabled,
    uint8_t checked, uint8_t presentationOnly) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, itemIndex, CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_ITEM, ^{
            status = CjguiSetComposableCommandMenuItemOnMain(session, itemIndex, commandId, title, menuGroup,
                                                              shortcut, menuSection, focusScope, enabled, checked,
                                                              presentationOnly);
        });
        return status;
    }
    return CjguiSetComposableCommandMenuItemOnMain(session, itemIndex, commandId, title, menuGroup,
                                                    shortcut, menuSection, focusScope, enabled, checked,
                                                    presentationOnly);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_completion_policy(
    uint64_t session,uint32_t itemIndex,uint32_t policy) {
    if(policy>1)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(!ctx.stagedComposableCommandMenuVersion || itemIndex>=ctx.stagedComposableCommandMenuItems.count)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.stagedComposableCommandMenuItems[itemIndex].completionPolicy=policy;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_identity(
    uint64_t session,uint32_t itemIndex,uint64_t declarationToken,
    uint64_t targetNodeId,int64_t targetResourceId,uint32_t targetNodeKind) {
    // A manual node reference has no business resource; -1 is its declared
    // absence, not a missing identity. Only values below the shared sentinel
    // are invalid.
    if (!declarationToken || !targetNodeId || targetResourceId<-1 || !targetNodeKind)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.stagedComposableCommandMenuVersion || itemIndex>=ctx.stagedComposableCommandMenuItems.count)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableCommandMenuItem *item=ctx.stagedComposableCommandMenuItems[itemIndex];
        if (!item.commandId.length) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        item.declarationToken=declarationToken;item.targetNodeId=targetNodeId;
        item.targetResourceId=targetResourceId;item.targetNodeKind=targetNodeKind;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_installed_history_continuity(uint64_t session,
    uint32_t itemIndex, uint64_t transfer, uint64_t previousToken, uint64_t stagedToken) {
    if (!transfer || !previousToken || !stagedToken || previousToken == stagedToken)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (ctx.stagedComposableCommandMenuVersion != ctx.composableSceneVersion ||
            ctx.installedRangeBasis.selectionTransferId != transfer ||
            itemIndex >= ctx.stagedComposableCommandMenuItems.count) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableCommandMenuItem *item = ctx.stagedComposableCommandMenuItems[itemIndex];
        if (!item.enabled || item.completionPolicy != 1 || item.declarationToken != stagedToken ||
            item.historyContinuityTransfer) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        item.historyContinuityTransfer = transfer;
        item.historyContinuityPreviousToken = previousToken;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiRefreshQueuedHistoryDeclarationAtSelection(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued, CjguiCaretInputSnapshot *installation,
    NSArray<CJGuiInternalComposableCommandMenuItem *> *previousMenu) {
    if (!installation || !CjguiInteractionIsTextHistory(queued) ||
        !CjguiInteractionHasOwnerReceiptPolicy(queued) || queued.ownerHandoff ||
        queued.originalHistoryDeclarationToken) return NO;
    CjguiInternalCommandSource source = queued.commandSource;
    CjguiInternalInstalledRangeCandidate actual = installation.candidate;
    CjguiCaretInputBranch *branch = queued.caretInputBranch;
    CJGuiInternalComposableSceneNode *focused = [ctx.composableSceneOverlay activeFocusableNode];
    if (!source.originSerial || !source.declarationToken || !queued.commandSourceWasKeyWindow ||
        NSApp.keyWindow != ctx.window || !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        source.sessionGeneration != actual.rendererSessionGeneration || queued.inputSessionGeneration != source.sessionGeneration ||
        source.bindingEpoch != actual.bindingEpoch || source.ownerVersion != installation.acceptedVersion ||
        source.capturedScene != ctx.composableSceneVersion ||
        source.focusedNodeId != actual.nodeId || source.focusedResourceId != actual.resourceId ||
        source.focusedNodeKind != installation.nodeKind || !focused ||
        focused.node.inputScope != queued.commandFocusScope ||
        !branch.valid || branch != ctx.caretInputBranch || branch.settledSequence != queued.inputPreviousSequence ||
        queued.inputPreviousSequence == UINT64_MAX || queued.inputSequence != queued.inputPreviousSequence + 1 ||
        !CjguiOriginalCommandSnapshotsEqual(queued.commandCaretSource, installation) ||
        !CjguiOriginalCommandSnapshotsEqual(queued.caretInputOrigin, installation) ||
        !CjguiOriginalCommandSnapshotsEqual(branch.result, installation) ||
        queued.commandCaretSource.acceptedSequence != installation.acceptedSequence ||
        queued.caretInputOrigin.acceptedSequence != installation.acceptedSequence ||
        branch.result.acceptedSequence != installation.acceptedSequence) return NO;

    CJGuiInternalComposableCommandMenuItem *prior = nil;
    for (CJGuiInternalComposableCommandMenuItem *item in previousMenu) {
        if (item.declarationToken == source.declarationToken && item.enabled && item.completionPolicy == 1 &&
            item.focusScope == queued.commandFocusScope && item.targetNodeId == source.targetNodeId &&
            item.targetResourceId == source.targetResourceId && item.targetNodeKind == source.targetNodeKind &&
            [item.shortcut isEqualToString:queued.formText]) {
            prior = item;
            break;
        }
    }
    if (!prior) return NO;
    CJGuiInternalComposableCommandMenuItem *replacement = nil;
    for (CJGuiInternalComposableCommandMenuItem *item in ctx.composableCommandMenuItems) {
        if (item.enabled && item.declarationToken && item.completionPolicy == prior.completionPolicy &&
            item.focusScope == prior.focusScope && item.targetNodeId == prior.targetNodeId &&
            item.targetResourceId == prior.targetResourceId && item.targetNodeKind == prior.targetNodeKind &&
            [item.shortcut isEqualToString:prior.shortcut] && [item.commandId isEqualToString:prior.commandId]) {
            if (replacement) return NO;
            replacement = item;
        }
    }
    if (!replacement || replacement.historyContinuityTransfer != actual.nonce ||
        replacement.historyContinuityPreviousToken != source.declarationToken ||
        replacement.declarationToken == source.declarationToken) return NO;

    // Native B can already own the key while the owner publishes B's menu.
    // Certify only the unchanged declaration for the same queued command and
    // exact installation. The FIFO, origin serial and caret sequence stay put.
    if (getenv("CJGUI_COMMAND_ORIGIN_TRACE")) fprintf(stderr,
        "CJGUI_HISTORY_DECLARATION_AT_SELECTION sequence=%llu transfer=%llu binding=%llu token=%llu:%llu\n",
        (unsigned long long)queued.inputSequence, (unsigned long long)actual.nonce,
        (unsigned long long)actual.bindingEpoch, (unsigned long long)source.declarationToken,
        (unsigned long long)replacement.declarationToken);
    queued.originalHistoryDeclarationToken = source.declarationToken;
    source.declarationToken = replacement.declarationToken;
    queued.commandSource = source;
    return YES;
}

static CjguiInternalRendererStatus CjguiCommitComposableCommandMenuWithInstallationOnMain(
    uint64_t session,CjguiCaretInputSnapshot *installation) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.stagedComposableCommandMenuVersion != ctx.composableSceneVersion ||
        !CjguiComposableCommandMenuStagingIsComplete(ctx)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if(installation && !CjguiCaretSnapshotMatchesActual(ctx,installation))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSArray<CJGuiInternalComposableCommandMenuItem *> *previousMenu = installation ? CjguiPublishedCommandSourceItems(ctx) : nil;
    BOOL menuProjectionChanged = CjguiCommitStagedComposableCommandMenu(ctx);
    BOOL rawChanged=NO;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if (!input) {
            if (CjguiRefreshQueuedHistoryDeclarationAtSelection(ctx, q, installation, previousMenu)) rawChanged = YES;
            continue;
        }
        CjguiTraceContextMenuKey(ctx,q,"menu_publish_scan");
        if(input.phase!=0 || input.refusalReason)continue;
        // Menu publication can precede delivery of the actual restore receipt.
        // Waiting presentation keys do not carry a menu declaration.
        if(CjguiOriginalKeyAwaitsPresentationCommit(ctx,input))continue;
        if (CjguiOriginalKeyAwaitsContextMenuHandoff(ctx,input)) {
            CjguiTraceContextMenuKey(ctx,q,"menu_publish_wait");
            continue;
        }
        CjguiOwnerSelectionHandoff *h=input.handoff;
        BOOL originalInstallation=installation && h.valid && h.installedBCommitted &&
            input.command.admissionAccepted && input.command.retiredByInstallation &&
            input.command.selectionHandoff==h && input.activation==input.command.originalActivation &&
            input.origin.originSerial==input.command.origin.originSerial &&
            input.origin.declarationToken==input.command.origin.declarationToken &&
            input.domain==input.command.producerDomain && input.actionSequence==input.command.pressSequence &&
            input.command.transferId==installation.candidate.nonce && h.transferId==installation.candidate.nonce &&
            h.installedBRootIdentity==h.identity && input.branch==h.branch && h.branch.valid &&
            ctx.caretInputBranch==h.branch && CjguiOriginalCommandSnapshotsEqual(h.installedB,installation);
        BOOL actualPrefix=installation && input.completedB && input.publicationB==installation &&
            input.branch.result==installation && input.branch.valid && ctx.caretInputBranch==input.branch;
        BOOL ackInstallation=installation && input.waitingHandoff &&
            CjguiOriginalKeyHasRangeHop(ctx,input,input.waitingHandoff) && input.waitingHandoff.installedBCommitted &&
            CjguiOriginalCommandSnapshotsEqual(input.waitingHandoff.installedB,installation);
        if(originalInstallation || actualPrefix || ackInstallation) {
            CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,installation);rawChanged=YES;
        } else if(!CjguiOriginalCommandDeclarationLive(ctx,input)) {
            CjguiPointerTerminalCustody *terminal=input.pointerTerminal;
            if(input.dependency==CjguiOriginalKeyOwnerEdit && !input.completedB &&
                h==ctx.ownerSelectionHandoff && !h.completed && CjguiOriginalKeyHasStructuralEdit(h) &&
                input.branch==h.branch && h.branch.valid && ctx.caretInputBranch==h.branch &&
                input.originalA==h.initialA && input.origin.sessionGeneration==h.generation &&
                input.origin.bindingEpoch==h.bindingEpoch && input.window==ctx.window &&
                input.event.window==ctx.window && NSApp.keyWindow==ctx.window)continue;
            // A key held under the actual stationary UP still belongs to
            // the pointer completion, even when BEGIN has no text client
            // yet. A menu refresh cannot certify or retire that completion.
            BOOL awaitsPointerEnd=input.dependency==CjguiOriginalKeyPointerEnd &&
                terminal && terminal==ctx.pointerTerminalCustody && !terminal.completed && !input.completedB &&
                input.origin.sessionGeneration==ctx.sessionGeneration && terminal.generation==ctx.sessionGeneration &&
                terminal.window==ctx.window && input.window==ctx.window &&
                input.event.window==ctx.window && NSApp.keyWindow==ctx.window &&
                (CjguiPointerMayAcquireOriginalKeySource(terminal) ||
                 (!input.declaration && CjguiPointerMayAcquireDragEndSource(terminal)) ||
                 (input.pointerHistorySource && !terminal.refusalReason && CjguiPointerHasStationaryEnd(terminal)));
            if(input.dependency==CjguiOriginalKeyPointerEnd && getenv("CJGUI_KEY_ENTRY_TRACE")) {
                fprintf(stderr,"CJGUI_POINTER_MENU_KEY phase=%s mono_ns=%llu time=%.9f key=%u type=%lu "
                    "scene=%llu transfer=%llu binding=%llu gesture=%llu end_sequence=%llu active=%d "
                    "begin_installed=%d end_installed=%d reason=%s\n",
                    awaitsPointerEnd ? "await_pointer_end" : "refused",
                    (unsigned long long)CjguiOwnerTraceNanoseconds(),input.event.timestamp,input.event.keyCode,
                    (unsigned long)input.event.type,(unsigned long long)ctx.composableSceneVersion,
                    (unsigned long long)installation.candidate.nonce,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
                    (unsigned long long)terminal.originalEnd.pointerStreamBindingEpoch,
                    (unsigned long long)terminal.originalEnd.pointerStreamLastSequence,
                    terminal==ctx.pointerTerminalCustody,terminal.acquiredAtBegin!=nil,terminal.completed,
                    terminal.refusalReason.UTF8String ?: "-");
            }
            if(awaitsPointerEnd)continue;
            input.refusalReason=@"original_declaration_replaced_without_installation";rawChanged=YES;
            CjguiTraceContextMenuKey(ctx,q,"menu_publish_refused");
        }
    }
    if(rawChanged)CjguiOwnerPumpTicketNoteWork(ctx);
    // NSApp.mainMenu projects only the current key window. A background
    // window keeps its own scalar command state without replacing that
    // process-global projection; a same-key state-only update rebuilds only
    // when the actual menu projection changes.
    if (menuProjectionChanged && ctx.window == NSApp.keyWindow) {
        CjguiRebuildComposableCommandMenuForKeyWindow();
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiCommitComposableCommandMenuOnMain(uint64_t session) {
    return CjguiCommitComposableCommandMenuWithInstallationOnMain(session,nil);
}

CjguiInternalRendererStatus cjgui_internal_renderer_commit_installed_selection_command_menu(uint64_t session,
    uint64_t transfer,uint64_t generation,uint64_t binding,int64_t version,int64_t revision) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        BOOL actualCurrent=actual && CjguiCaretSnapshotMatchesActual(ctx,actual);
        if(!transfer || !actual || ctx.sessionGeneration!=generation || actual.candidate.nonce!=transfer ||
            actual.candidate.bindingEpoch!=binding || ctx.ownedTextSessionBindingEpoch!=binding ||
            actual.acceptedVersion!=version || ctx.selectionReceiptOwnerVersion!=version ||
            ctx.selectionReceiptOwnerRevision!=revision || !actualCurrent) {
            if(getenv("CJGUI_COMMAND_ORIGIN_TRACE"))fprintf(stderr,
                "CJGUI_INSTALLED_COMMAND_PUBLICATION_REFUSED transfer=%llu:%llu generation=%llu:%llu binding=%llu:%llu:%llu owner=%lld:%lld:%lld revision=%lld:%lld actual_current=%d\n",
                (unsigned long long)transfer,(unsigned long long)actual.candidate.nonce,
                (unsigned long long)generation,(unsigned long long)ctx.sessionGeneration,
                (unsigned long long)binding,(unsigned long long)actual.candidate.bindingEpoch,
                (unsigned long long)ctx.ownedTextSessionBindingEpoch,(long long)version,
                (long long)actual.acceptedVersion,(long long)ctx.selectionReceiptOwnerVersion,
                (long long)revision,(long long)ctx.selectionReceiptOwnerRevision,actualCurrent);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        // Use the already recorded actual completion/prefix object, rather
        // than replacing any raw key's frozen proof with this readback.
        CjguiCaretInputSnapshot *recorded=actual;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
            if(q.originalCommandKey.publicationB.candidate.nonce==transfer &&
                CjguiOriginalCommandSnapshotsEqual(q.originalCommandKey.publicationB,actual)) {
                recorded=q.originalCommandKey.publicationB;break;
            }
        return CjguiCommitComposableCommandMenuWithInstallationOnMain(session,recorded);
    });
}

CjguiInternalRendererStatus
cjgui_internal_renderer_commit_composable_command_menu(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_COMMIT, ^{
            status = CjguiCommitComposableCommandMenuOnMain(session);
        });
        return status;
    }
    return CjguiCommitComposableCommandMenuOnMain(session);
}
