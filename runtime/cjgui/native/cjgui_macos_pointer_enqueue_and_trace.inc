static void CjguiTraceSelectionTransferScalar(CJGuiInternalSession *ctx,
    uint64_t transferId, uint64_t ownerTurn, uint64_t sceneVersion,
    uint32_t phase, uint64_t value) {
    if (!ctx || !CjguiOwnerPhaseTraceEnabled()) return;
    (void)CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
        ctx.rendererSessionToken, ownerTurn, transferId, value,
        ctx.sessionGeneration, phase, sceneVersion);
}

static void CjguiTraceSelectionTransferInstalled(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule, CjguiInstalledRangeState *basis,
    uint64_t proxyGeneration, uint64_t selectionRevision) {
    if (!ctx || !capsule || !basis || !CjguiOwnerPhaseTraceEnabled()) return;
    uint64_t ownerTurn = CjguiOwnerTraceCurrentTurn();
    uint64_t transferId = capsule.transferId;
    uint64_t sceneVersion = capsule.bSceneVersion;
    ctx.selectionTraceTransferId = transferId;
    ctx.selectionTraceSessionGeneration = ctx.sessionGeneration;
    ctx.selectionTraceOwnerTurn = ownerTurn;
    ctx.selectionTraceSceneVersion = sceneVersion;
    ctx.selectionTraceBindingEpoch = capsule.bBindingEpoch;
    ctx.selectionTraceNodeId = capsule.bNodeId;
    ctx.selectionTraceResourceId = capsule.bResourceId;
    ctx.selectionTraceProjectionVersion = capsule.bProjectionVersion;
    ctx.selectionTraceProxyGeneration = proxyGeneration;
    ctx.selectionTraceSelectionRevision = selectionRevision;
    ctx.selectionTraceStart16 = basis.actualSelectionStart16;
    ctx.selectionTraceEnd16 = basis.actualSelectionEnd16;
    ctx.selectionTraceDrawEncoded = NO;

    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_INSTALLED, 1);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_BINDING_EPOCH, capsule.bBindingEpoch);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_NODE_ID, capsule.bNodeId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RESOURCE_ID, (uint64_t)capsule.bResourceId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROJECTION_VERSION, capsule.bProjectionVersion);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROXY_GENERATION, proxyGeneration);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_REVISION, selectionRevision);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_START16, basis.actualSelectionStart16);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_END16, basis.actualSelectionEnd16);
}

static uint64_t CjguiSelectionTraceMilliPoints(CGFloat value) {
    if (!isfinite(value) || value > (CGFloat)LLONG_MAX / 1000.0 ||
        value < (CGFloat)LLONG_MIN / 1000.0) return UINT64_MAX;
    return (uint64_t)(int64_t)llround(value * 1000.0);
}


static void CjguiCapturePrecisePointer(CJGuiInternalQueuedInteraction *interaction,
                                       CJGuiInternalComposableSceneNode *node, NSPoint point) {
    if (!interaction || !node || !isfinite(point.x) || !isfinite(point.y)) return;
    interaction.pointerX = (int64_t)llround(point.x);
    interaction.pointerY = (int64_t)llround(point.y);
    interaction.precisePointerX = (double)point.x;
    interaction.precisePointerY = (double)point.y;
    interaction.pointerTranslateX = node.geometry.translateX;
    interaction.pointerTranslateY = node.geometry.translateY;
    interaction.hasPrecisePointer = YES;
}

// The retained NSEvent carries its original coordinate lifetime through an
// AppKit responder change or an existing deferred delivery.
static char kCjguiPointerPresentationEventKey;
typedef struct {
    CjguiMacPointerPresentationEvent event;
    NSPoint point;
} CjguiMacPointerPresentationScope;
static _Thread_local CjguiMacPointerPresentationScope gCjguiPointerPresentationScope;

static void CjguiTrackPointerPresentationEvent(CJGuiInternalSession *ctx, NSWindow *window, NSEvent *event) {
    uint32_t kind;
    switch (event.type) {
        case NSEventTypeLeftMouseDown: kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN; break;
        case NSEventTypeLeftMouseDragged: kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE; break;
        case NSEventTypeLeftMouseUp: kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END; break;
        default: return;
    }
    if (!ctx || ctx.destroyed || !ctx.sessionGeneration || event.window != window ||
        objc_getAssociatedObject(event, &kCjguiPointerPresentationEventKey)) return;
    uint64_t generation = 0;
    uint64_t coordinate = cjgui_internal_renderer_coordinate_lifetime(ctx.rendererSessionToken, &generation);
    CjguiMacPointerPresentationEvent origin = {
        .generation = ctx.sessionGeneration,
        .coordinate = generation == ctx.sessionGeneration ? coordinate : 0,
        .layer = (uint64_t)(uintptr_t)(__bridge void *)ctx.view.metalLayer,
        .eventNanoseconds = CjguiFrameCadenceHostNanoseconds(event.timestamp),
        .eventKind = kind,
    };
    NSValue *fact = [NSValue valueWithBytes:&origin objCType:@encode(CjguiMacPointerPresentationEvent)];
    objc_setAssociatedObject(event, &kCjguiPointerPresentationEventKey, fact, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static CjguiMacPointerPresentationEvent CjguiReadPointerPresentationEvent(NSEvent *event) {
    CjguiMacPointerPresentationEvent result = {0};
    NSValue *fact = objc_getAssociatedObject(event, &kCjguiPointerPresentationEventKey);
    [fact getValue:&result size:sizeof(result)];
    return result;
}

static CjguiMacPointerPresentationScope CjguiEnterPointerPresentationScope(NSEvent *event, NSPoint point) {
    CjguiMacPointerPresentationScope previous = gCjguiPointerPresentationScope;
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){CjguiReadPointerPresentationEvent(event), point};
    return previous;
}

static CjguiMacPointerPresentationEvent CjguiPointerPresentationForQueuedPoint(
    CJGuiInternalSession *session, uint32_t kind, NSPoint point) {
    CjguiMacPointerPresentationScope capture = gCjguiPointerPresentationScope;
    if (capture.event.eventKind == kind && capture.event.generation == session.sessionGeneration &&
        NSEqualPoints(capture.point, point)) return capture.event;
    return (CjguiMacPointerPresentationEvent){0};
}

// Join the existing admitted FIFO identity to the product's consumed event.
// This diagnostic neither allocates an input identity nor changes admission.
static void CjguiTraceAdmittedPointer(CJGuiInternalSession *session,
                                      CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction || interaction.pointerStreamSessionGeneration == 0) return;
    if (CjguiOwnerPhaseTraceEnabled()) {
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.pointerStreamLastSequence,
            interaction.pointerStreamSessionGeneration, 327, interaction.pointerStreamBindingEpoch);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.pointerStreamPreviousSequence,
            interaction.pointerStreamSessionGeneration, 328, interaction.pointerStreamPhase);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.nodeId,
            interaction.pointerStreamSessionGeneration, 329, interaction.projectionVersion);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.kind,
            interaction.pointerStreamSessionGeneration, 330, interaction.pointerStreamLastSequence);
    }
    if (getenv("CJGUI_TRACE_POINTER_GEOMETRY") == NULL) return;
    static uint32_t count = 0;
    if (count >= 1024) return;
    count += 1;
    fprintf(stderr, "CJGUI_POINTER_ADMITTED mono_ns=%llu input_key=%llu:%llu:%llu:%llu:%llu "
        "phase=%u node=%llu scene=%llu previous=%llu sample=%u\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(),
        (unsigned long long)session.rendererSessionToken,
        (unsigned long long)interaction.pointerStreamSessionGeneration,
        (unsigned long long)interaction.pointerStreamBindingEpoch,
        (unsigned long long)interaction.pointerStreamFirstSequence,
        (unsigned long long)interaction.pointerStreamLastSequence,
        interaction.pointerStreamPhase, (unsigned long long)interaction.nodeId,
        (unsigned long long)interaction.projectionVersion,
        (unsigned long long)interaction.pointerStreamPreviousSequence, count);
}

static BOOL CjguiEnqueueComposableCapturedPointerInteraction(CJGuiInternalSession *session,
                                                             uint32_t kind,
                                                             CJGuiInternalComposableSceneNode *node,
                                                             NSPoint point,
                                                             uint64_t gestureEpoch) {
    if (!session || session.destroyed || !node || !isfinite(point.x) || !isfinite(point.y)) return NO;
    BOOL pointerStreamKind = kind >= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN &&
        kind <= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL;
    BOOL pointerStreamKnown = pointerStreamKind && gestureEpoch != 0;
    uint64_t streamSequence = 0;
    uint64_t streamPreviousSequence = 0;
    if (pointerStreamKind && !pointerStreamKnown) {
        // An unidentifiable legacy pointer event breaks any active coverage
        // claim. Keep delivering the event through the established FIFO, but
        // require a fresh BEGIN before sequence metadata can become known.
        session.activePointerStreamBindingEpoch = 0;
        session.nextPointerStreamSequence = 0;
    }
    if (pointerStreamKnown) {
        if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
            // The overlay supplies its existing, monotonically allocated
            // gesture binding epoch. Never create a second identity here.
            if (gestureEpoch <= session.lastPointerStreamBindingEpoch) return NO;
            streamSequence = 1;
        } else {
            // An update/terminal can only advance the stream opened by the
            // exact BEGIN epoch. Late callbacks from a prior capture are not
            // admitted into a later stream's sequence.
            if (session.activePointerStreamBindingEpoch != gestureEpoch ||
                session.nextPointerStreamSequence == 0 ||
                session.nextPointerStreamSequence == UINT64_MAX) return NO;
            streamSequence = session.nextPointerStreamSequence;
            streamPreviousSequence = streamSequence - 1;
        }
    }
    uint64_t coordinateSessionGeneration=0;
    uint64_t coordinateEpoch=cjgui_internal_renderer_coordinate_lifetime(
        session.rendererSessionToken,&coordinateSessionGeneration);
    if(!coordinateEpoch) coordinateSessionGeneration=0;
    uint32_t nodeIndex = node.index;
    uint64_t nodeId = node.node.nodeId;
    int64_t resourceId = node.node.resourceId;
    uint32_t nodeKind = node.node.nodeKind;
    // Sparse COW nodes retain the projection version of their first accepted
    // payload. The input FIFO belongs to the currently committed scene,
    // including when it reuses that payload; never stamp the stale node POD.
    uint64_t acceptedVersion = session.composableSceneVersion;
    // A cancelled press names its retained original node even after removal.
    // It terminates routing only and cannot authorize a replacement target.
    BOOL retainedPressTerminal = gestureEpoch != 0 &&
        (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL ||
         kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_END);
    if (nodeId == 0 || (!retainedPressTerminal && nodeIndex >= session.composableNodes.count)) return NO;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    // Only adjacent updates for exactly one captured identity can merge. A
    // terminal end/cancel is deliberately never coalesced behind a move.
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE && last &&
        pointerStreamKnown &&
        last.kind == kind && last.nodeId == nodeId && last.resourceId == resourceId &&
        last.nodeKind == nodeKind && last.projectionVersion == acceptedVersion &&
        last.bindingEpoch == gestureEpoch &&
        last.pointerStreamSessionGeneration == session.sessionGeneration &&
        last.pointerStreamBindingEpoch == gestureEpoch &&
        last.pointerStreamPhase == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
        last.coordinateSessionGeneration == coordinateSessionGeneration &&
        last.coordinateEpoch == coordinateEpoch) {
        CjguiCapturePrecisePointer(last, node, point);
        last.pointerPresentationEvent = CjguiPointerPresentationForQueuedPoint(session, kind, point);
        if (CjguiInputTraceEnabled()) last.inputTrace = (CjguiInternalInputTrace){0};
        last.modifierFlags = session.pointerModifierFlags;
        last.pointerStreamLastSequence = streamSequence;
        if (session.pointerTerminalCustody.lastMove == last)
            CjguiSetPointerMoveDisposition(session.pointerTerminalCustody,last,0);
        session.nextPointerStreamSequence = streamSequence + 1;
        CjguiTraceAdmittedPointer(session, last);
        CjguiOwnerPumpTicketNoteWork(session);
        return YES;
    }
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        if (pointerStreamKnown &&
            (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
             kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL)) {
            session.activePointerStreamBindingEpoch = 0;
            session.nextPointerStreamSequence = 0;
        }
        return NO;
    }
    CJGuiInternalQueuedInteraction *interaction =
        [[CJGuiInternalQueuedInteraction alloc] initWithKind:kind recordIndex:nodeIndex
                                               selectionStart:0 selectionEnd:0 formText:@""
                                               nodeId:nodeId projectionVersion:acceptedVersion
                                                   resourceId:resourceId nodeKind:nodeKind];
    if (!interaction) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        if (pointerStreamKnown &&
            (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
             kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL)) {
            session.activePointerStreamBindingEpoch = 0;
            session.nextPointerStreamSequence = 0;
        }
        return NO;
    }
    CjguiCapturePrecisePointer(interaction, node, point);
    interaction.pointerPresentationEvent = CjguiPointerPresentationForQueuedPoint(session, kind, point);
    interaction.modifierFlags = session.pointerModifierFlags;
    interaction.bindingEpoch = gestureEpoch;
    interaction.coordinateSessionGeneration=coordinateSessionGeneration;
    interaction.coordinateEpoch=coordinateEpoch;
    if (pointerStreamKnown) {
        interaction.pointerStreamSessionGeneration = session.sessionGeneration;
        interaction.pointerStreamBindingEpoch = gestureEpoch;
        interaction.pointerStreamFirstSequence = streamSequence;
        interaction.pointerStreamLastSequence = streamSequence;
        interaction.pointerStreamPreviousSequence = streamPreviousSequence;
        interaction.pointerStreamPhase = kind;
    }
    if (pointerStreamKnown && kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
        CjguiInternalRendererPointerBeginOrigin origin = {
            .sessionGeneration = session.sessionGeneration,
            .coordinateEpoch = coordinateEpoch, .gestureEpoch = gestureEpoch,
            .sceneVersion = acceptedVersion, .nodeId = nodeId, .resourceId = resourceId,
            .nodeKind = nodeKind, .acceptedBindingEpoch = node.node.acceptedBindingEpoch,
        };
        if (!CjguiRetainPointerBeginOrigin(session.rendererSessionToken, origin)) return NO;
    }
    interaction.physicalProducerNonce=session.physicalProducerDepth ? session.physicalProducerNonce : 0;
    if (CjguiInputTraceEnabled() && gCjguiInputTraceScope.sourceSession == session.rendererSessionToken &&
        gCjguiInputTraceScope.sourceGeneration == session.sessionGeneration)
        interaction.inputTrace = gCjguiInputTraceScope;
    [session.pendingInteractions addObject:interaction];
    CjguiRecordPointerTerminalCustody(session,interaction);
    CjguiOwnerPumpTicketNoteWork(session);
    CjguiTraceAdmittedPointer(session, interaction);
    if (pointerStreamKnown) {
        if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
            session.lastPointerStreamBindingEpoch = gestureEpoch;
            session.activePointerStreamBindingEpoch = gestureEpoch;
            session.nextPointerStreamSequence = 2;
        } else if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
                   kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL) {
            session.activePointerStreamBindingEpoch = 0;
            session.nextPointerStreamSequence = 0;
        } else {
            session.nextPointerStreamSequence = streamSequence + 1;
        }
    }
#ifdef CJGUI_INTERNAL_TESTING
    session.testComposableLastEnqueuedKind = kind;
    session.testComposableLastEnqueuedNodeId = nodeId;
    session.testComposableLastEnqueuedProjectionVersion = acceptedVersion;
    session.testComposableMaxPendingInteractionCount = (uint32_t)MIN(
        UINT32_MAX, MAX((NSUInteger)session.testComposableMaxPendingInteractionCount, session.pendingInteractions.count));
#endif
    return YES;
}

static BOOL CjguiEnqueueComposablePointerInteraction(CJGuiInternalSession *session,
                                                     uint32_t kind,
                                                     CJGuiInternalComposableSceneNode *node,
                                                     NSPoint point) {
    return CjguiEnqueueComposableCapturedPointerInteraction(session, kind, node, point, 0);
}

static void CjguiClearComposableTextDecorations(CJGuiInternalComposableSceneNode *node) {
    if (!node) return;
    node.textSelectionRects = @[];
    node.textSelectionTransferId = 0;
    node.textDeclaredSelectionDecorations = @[];
    node.textMarkedRects = @[];
    node.textCaretRect = NSZeroRect;
    node.textCaretIsDeclared = NO;
    node.textScrollbarRect = NSZeroRect;
}
