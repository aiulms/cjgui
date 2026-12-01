// Bounded off-main layout worker, immutable results, and release accounting.

#ifdef CJGUI_INTERNAL_TESTING
static atomic_uint_fast64_t CjguiTestSealedRasterLayoutCreateCount = ATOMIC_VAR_INIT(0);
#endif

static NSUInteger CjguiReadonlyTextLineLimit(CjguiInternalRendererComposableNode raw) {
    if (raw.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        raw.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON) return 0;
    return raw.textMaxLines ?: (raw.textOverflow == 1 ? 1 : 0);
}

static void CjguiPrepareTerminalEllipsis(CjguiPreparedTextNodeLayout *p);

static CjguiPreparedTextNodeLayout *CjguiCreateSealedRasterLayout(
    CjguiTextRasterSourceCredential *source) {
#ifdef CJGUI_INTERNAL_TESTING
    atomic_fetch_add_explicit(&CjguiTestSealedRasterLayoutCreateCount, 1, memory_order_relaxed);
#endif
    if (!CjguiTextRasterSourceCanSeal(source)) return nil;
    if (source.readonlyGeometry) return source.readonlyGeometry;
    NSDictionary *description = source.layoutDescription;
    NSValue *containerSizeValue = description[@"container_size"];
    NSNumber *lineBreakValue = description[@"container_line_break"];
    NSNumber *maximumLinesValue = description[@"container_max_lines"];
    NSNumber *paddingValue = description[@"container_padding"];
    NSNumber *tracksWidthValue = description[@"container_tracks_width"];
    NSNumber *tracksHeightValue = description[@"container_tracks_height"];
    NSValue *textRectValue = description[@"text_rect"];
    if (!containerSizeValue || !lineBreakValue || !maximumLinesValue || !paddingValue ||
        !tracksWidthValue || !tracksHeightValue || !textRectValue) return nil;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:source.frozenAttributedBody];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    layoutManager.allowsNonContiguousLayout = [description[@"lm_noncontiguous"] boolValue] &&
        ![description[@"sealed_contiguous_input"] boolValue];
    layoutManager.backgroundLayoutEnabled = [description[@"lm_background"] boolValue];
    layoutManager.usesFontLeading = [description[@"lm_font_leading"] boolValue];
    layoutManager.showsInvisibleCharacters = [description[@"lm_invisible"] boolValue];
    layoutManager.showsControlCharacters = [description[@"lm_controls"] boolValue];
    [storage addLayoutManager:layoutManager];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:containerSizeValue.sizeValue];
    container.lineFragmentPadding = paddingValue.doubleValue;
    container.lineBreakMode = (NSLineBreakMode)lineBreakValue.integerValue;
    container.maximumNumberOfLines = maximumLinesValue.unsignedIntegerValue;
    container.widthTracksTextView = tracksWidthValue.boolValue;
    container.heightTracksTextView = tracksHeightValue.boolValue;
    [layoutManager addTextContainer:container];
    for (NSDictionary *run in source.temporaryAttributeRuns) {
        NSRange range = [run[@"range"] rangeValue];
        NSDictionary *attributes = run[@"attributes"];
        if (range.location > storage.length || range.length > storage.length - range.location ||
            ![attributes isKindOfClass:NSDictionary.class]) return nil;
        if (range.length > 0) [layoutManager addTemporaryAttributes:attributes forCharacterRange:range];
    }
    CjguiPreparedTextNodeLayout *prepared = [CjguiPreparedTextNodeLayout new];
    prepared.storage = storage;
    prepared.layoutManager = layoutManager;
    prepared.container = container;
    prepared.textRect = textRectValue.rectValue;
    prepared.contentAlignX = [description[@"content_align_x"] longLongValue];
    prepared.contentAlignY = [description[@"content_align_y"] longLongValue];
    prepared.sourceScroll = [description[@"scroll"] doubleValue];
    prepared.positionLines = [NSMutableDictionary dictionary];
    prepared.defaultLineHeight = CjguiComposableLineHeight([description[@"line_height_points"] doubleValue]);
    if (prepared.defaultLineHeight == 0.0 && storage.length > 0) {
        NSFont *font = [storage attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        if (font) prepared.defaultLineHeight = ceil([layoutManager defaultLineHeightForFont:font]);
    }
    if ([description[@"readonly_tail_ellipsis"] boolValue] &&
        container.maximumNumberOfLines > 0 && container.lineBreakMode == NSLineBreakByTruncatingTail)
        CjguiPrepareTerminalEllipsis(prepared);
    return prepared;
}

static dispatch_queue_t CjguiTextPreparationWorkerQueue(void) {
    dispatch_once(&gCjguiTextPreparationQueueOnce, ^{
        dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_USER_INITIATED, 0);
        gCjguiTextPreparationQueue = dispatch_queue_create(
            "org.cjgui.composable-text-preparation", attributes);
    });
    return gCjguiTextPreparationQueue;
}

void cjgui_internal_renderer_owner_notify_work(void);
// Capacity is published under the existing text-worker lock. Notify only
// after releasing it, without capturing any job/preparation/native object.
static void CjguiTextPreparationNotifyCapacityAfterUnlock(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ cjgui_internal_renderer_owner_notify_work(); });
}

static void CjguiTextPreparationRemoveWaiterLocked(CjguiComposablePreparation *preparation) {
    if (!preparation || !preparation.textLayoutWaitTicket) return;
    for (NSUInteger index = 0; index < gCjguiTextPreparationWaiterCount; index++) {
        CjguiTextPreparationWaiter waiter = gCjguiTextPreparationWaiters[index];
        if (waiter.sessionToken != preparation.sessionToken ||
            waiter.sessionGeneration != preparation.sessionGeneration ||
            waiter.preparationId != preparation.preparationId ||
            waiter.ticket != preparation.textLayoutWaitTicket) continue;
        for (NSUInteger move = index + 1; move < gCjguiTextPreparationWaiterCount; move++)
            gCjguiTextPreparationWaiters[move - 1] = gCjguiTextPreparationWaiters[move];
        gCjguiTextPreparationWaiterCount--;
        memset(&gCjguiTextPreparationWaiters[gCjguiTextPreparationWaiterCount], 0,
               sizeof(gCjguiTextPreparationWaiters[0]));
        uint64_t charge = waiter.reservedBytes;
        if (charge <= gCjguiTextPreparationReservedBytes)
            gCjguiTextPreparationReservedBytes -= charge;
        else
            gCjguiTextPreparationReservedBytes = 0;
        CjguiTextPreparationNotifyCapacityAfterUnlock();
        break;
    }
    preparation.textLayoutWaitTicket = 0;
    preparation.textLayoutReservedBytes = 0;
}

static void CjguiTextPreparationReleaseSlotLocked(CjguiTextPreparationWorkerJob *job) {
    if (!job || job.workerLive || job.consumerLive || job.slotIndex >= CjguiTextPreparationWorkerSlotCount ||
        gCjguiTextPreparationWorkerSlots[job.slotIndex] != job) return;
    gCjguiTextPreparationWorkerSlots[job.slotIndex] = nil;
    if (job.reservedBytes <= gCjguiTextPreparationReservedBytes)
        gCjguiTextPreparationReservedBytes -= job.reservedBytes;
    else
        gCjguiTextPreparationReservedBytes = 0;
    job.reservedBytes = 0;
    job.input = nil;
    job.sourceLayout = nil;
    job.painter = nil;
    job.sourceCredential = nil;
    job.tiles = nil;
    CjguiTextPreparationNotifyCapacityAfterUnlock();
}

// Transfers the conservative two-graph reservation from a completed worker
// job to a detached B spare. The worker has exited and the spare owns both
// graphs before this is called; the byte charge remains globally accounted.
static uint64_t CjguiTextPreparationReleaseSlotKeepingChargeLocked(CjguiTextPreparationWorkerJob *job) {
    if (!job || job.workerLive || job.slotIndex >= CjguiTextPreparationWorkerSlotCount ||
        gCjguiTextPreparationWorkerSlots[job.slotIndex] != job) return 0;
    uint64_t charge = job.reservedBytes;
    gCjguiTextPreparationWorkerSlots[job.slotIndex] = nil;
    job.consumerLive = NO;
    job.reservedBytes = 0;
    job.input = nil;
    job.sourceLayout = nil;
    job.painter = nil;
    job.sourceCredential = nil;
    job.tiles = nil;
    CjguiTextPreparationNotifyCapacityAfterUnlock();
    return charge;
}

static NSUInteger CjguiTextPreparationAvailableSlotLocked(void) {
    for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++)
        if (!gCjguiTextPreparationWorkerSlots[index]) return index;
    return NSNotFound;
}

typedef NS_ENUM(uint32_t, CjguiTextPreparationAdmission) {
    CjguiTextPreparationAdmissionStarted = 1,
    CjguiTextPreparationAdmissionWaiting = 2,
    CjguiTextPreparationAdmissionNotAdmitted = 3
};

static CjguiTextPreparationWorkerJob *CjguiTextPreparationReserve(
    CjguiComposablePreparation *preparation, uint64_t reservedBytes,
    CjguiTextPreparationAdmission *outAdmission) {
    if (outAdmission) *outAdmission = CjguiTextPreparationAdmissionNotAdmitted;
    if (!preparation || !outAdmission) return nil;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (!preparation.textLayoutWaitTicket) {
        if (reservedBytes == 0 || reservedBytes > CjguiTextPreparationWorkerMaxBytesPerJob ||
            reservedBytes > CjguiTextPreparationWorkerMaxReservedBytes -
                MIN(gCjguiTextPreparationReservedBytes, (uint64_t)CjguiTextPreparationWorkerMaxReservedBytes)) {
            preparation.textLayoutAdmissionState = CjguiTextPreparationAdmissionNotAdmitted;
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            return nil;
        }
        if (gCjguiTextPreparationWaiterCount >= CjguiTextPreparationWorkerWaiterCapacity) {
            preparation.textLayoutAdmissionState = CjguiTextPreparationAdmissionNotAdmitted;
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            return nil;
        }
        uint64_t ticket = gCjguiTextPreparationNextTicket++;
        if (!ticket || !gCjguiTextPreparationNextTicket) {
            gCjguiTextPreparationNextTicket = 1;
            ticket = gCjguiTextPreparationNextTicket++;
        }
        preparation.textLayoutWaitTicket = ticket;
        gCjguiTextPreparationWaiters[gCjguiTextPreparationWaiterCount++] =
            (CjguiTextPreparationWaiter){preparation.sessionToken, preparation.sessionGeneration,
                                         preparation.preparationId, ticket, reservedBytes};
        preparation.textLayoutReservedBytes = reservedBytes;
        gCjguiTextPreparationReservedBytes = CjguiSaturatingAddU64(
            gCjguiTextPreparationReservedBytes, reservedBytes);
    }
    CjguiTextPreparationWaiter first = gCjguiTextPreparationWaiters[0];
    BOOL isHead = first.sessionToken == preparation.sessionToken &&
        first.sessionGeneration == preparation.sessionGeneration &&
        first.preparationId == preparation.preparationId &&
        first.ticket == preparation.textLayoutWaitTicket;
    NSUInteger slotIndex = isHead ? CjguiTextPreparationAvailableSlotLocked() : NSNotFound;
    if (slotIndex == NSNotFound) {
        preparation.textLayoutAdmissionState = CjguiTextPreparationAdmissionWaiting;
        *outAdmission = CjguiTextPreparationAdmissionWaiting;
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        return nil;
    }
    CjguiTextPreparationWorkerJob *job = [CjguiTextPreparationWorkerJob new];
    job.generation = gCjguiTextPreparationNextGeneration++;
    if (!job.generation || !gCjguiTextPreparationNextGeneration) {
        gCjguiTextPreparationNextGeneration = 1;
        job.generation = gCjguiTextPreparationNextGeneration++;
    }
    job.slotIndex = slotIndex;
    job.reservedBytes = preparation.textLayoutReservedBytes;
    job.state = CjguiTextPreparationWorkerStateQueued;
    job.consumerLive = YES;
    gCjguiTextPreparationWorkerSlots[slotIndex] = job;
    for (NSUInteger move = 1; move < gCjguiTextPreparationWaiterCount; move++)
        gCjguiTextPreparationWaiters[move - 1] = gCjguiTextPreparationWaiters[move];
    gCjguiTextPreparationWaiterCount--;
    memset(&gCjguiTextPreparationWaiters[gCjguiTextPreparationWaiterCount], 0,
           sizeof(gCjguiTextPreparationWaiters[0]));
    preparation.textLayoutWaitTicket = 0;
    preparation.textLayoutReservedBytes = 0;
    preparation.textLayoutAdmissionState = CjguiTextPreparationAdmissionStarted;
    *outAdmission = CjguiTextPreparationAdmissionStarted;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return job;
}

static CJGuiInternalComposableSceneNode *CjguiTextPreparationNodeSnapshot(
    CjguiTextPreparationWorkerInput *input, NSSize extent) {
    if (!input) return nil;
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    node.node = input.node;
    node.geometry = input.geometry;
    node.styleRunsSignature = input.styleRunsSignature;
    node.value = input.body;
    node.textMeasuredSource = input.body;
    node.textMeasuredWidth = NSWidth(input.textRect);
    node.textMeasuredFontSize = input.node.fontSize;
    node.textMeasuredLetterSpacing = input.node.letterSpacing;
    node.textMeasuredLineHeight = input.node.lineHeightPoints;
    node.textMeasuredFontWeight = input.node.fontWeight;
    node.textMeasuredFontFamily = input.node.fontFamily;
    node.textMeasuredNodeKind = input.node.nodeKind;
    node.textMeasuredExtent = extent;
    node.textMeasureValid = YES;
    return node;
}

static CjguiPreparedTextNodeLayout *CjguiTextPreparationLayoutFromAttributedBody(
    CjguiTextPreparationWorkerInput *input, NSAttributedString *attributedBody) {
    if (!input || !attributedBody || ![attributedBody.string isEqualToString:input.body]) return nil;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attributedBody];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    if (input.sourceGraphConfigurationPresent) {
        layoutManager.allowsNonContiguousLayout = input.layoutAllowsNonContiguous;
        layoutManager.usesFontLeading = input.layoutUsesFontLeading;
        layoutManager.showsInvisibleCharacters = input.layoutShowsInvisibleCharacters;
        layoutManager.showsControlCharacters = input.layoutShowsControlCharacters;
    }
    layoutManager.backgroundLayoutEnabled = NO;
    [storage addLayoutManager:layoutManager];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:input.containerSize];
    container.widthTracksTextView = NO;
    container.lineFragmentPadding = input.sourceGraphConfigurationPresent ? input.containerPadding : 0.0;
    if (input.sourceGraphConfigurationPresent) {
        container.lineBreakMode = input.containerLineBreakMode;
        container.maximumNumberOfLines = input.containerMaximumNumberOfLines;
        container.heightTracksTextView = input.containerHeightTracksTextView;
    }
    [layoutManager addTextContainer:container];
    for (NSDictionary *run in input.sourceTemporaryAttributeRuns ?: @[]) {
        NSRange range = [run[@"range"] rangeValue];
        NSDictionary *attributes = run[@"attributes"];
        if (range.location > storage.length || range.length > storage.length - range.location ||
            ![attributes isKindOfClass:NSDictionary.class]) return nil;
        if (range.length) [layoutManager addTemporaryAttributes:attributes forCharacterRange:range];
    }
    CjguiPreparedTextNodeLayout *prepared = [CjguiPreparedTextNodeLayout new];
    prepared.storage = storage;
    prepared.layoutManager = layoutManager;
    prepared.container = container;
    prepared.textRect = input.textRect;
    prepared.metricSignature = input.metricSignature;
    prepared.positionLines = [NSMutableDictionary dictionary];
    prepared.defaultLineHeight = CjguiComposableLineHeight(input.node.lineHeightPoints) > 0.0
        ? input.node.lineHeightPoints : ceil([layoutManager defaultLineHeightForFont:input.baseFont]);
    return prepared;
}

static BOOL CjguiTextPreparationForceCompleteLayout(CjguiPreparedTextNodeLayout *layout) {
    if (!layout || !layout.storage || !layout.layoutManager || !layout.container) return NO;
    [layout.layoutManager ensureLayoutForTextContainer:layout.container];
    return layout.storage.length == 0 ||
        layout.layoutManager.firstUnlaidCharacterIndex >= layout.storage.length;
}

static void CjguiTextPreparationTestWorkerGate(void) {
#ifdef CJGUI_INTERNAL_TESTING
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (gCjguiTextPreparationTestGateClosed) {
        gCjguiTextPreparationTestWorkerAtGate = YES;
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
        while (gCjguiTextPreparationTestGateClosed)
            pthread_cond_wait(&gCjguiTextPreparationTestGateCondition,
                              &gCjguiTextPreparationWorkerLock);
        gCjguiTextPreparationTestWorkerAtGate = NO;
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
#endif
}

static uint64_t CjguiSelectionBWorkerTrace(CjguiTextPreparationWorkerJob *job,
    CjguiTextPreparationWorkerInput *input, uint32_t kind, uint32_t phase, uint64_t span) {
    if (!CjguiOwnerPhaseTraceEnabled() || !job || !input) return 0;
    if (kind == CJGUI_OWNER_TRACE_PHASE_END && !span) return 0;
    // `dispatch` here is this private worker's real reservation generation.
    // No view or mutable graph is read, no watch or formatted I/O is installed.
    return CjguiOwnerTraceAppend(kind, input.sessionToken, job.traceOwnerTurn,
        job.traceTransferId, job.generation, input.sessionGeneration, phase, span);
}

static void CjguiRunTextPreparationWorker(CjguiTextPreparationWorkerJob *job) {
    CjguiTextPreparationTestWorkerGate();
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (!job || job.cancelled || !job.consumerLive) {
        if (job) {
            job.workerLive = NO;
            job.state = CjguiTextPreparationWorkerStateCancelled;
            CjguiTextPreparationReleaseSlotLocked(job);
        }
#ifdef CJGUI_INTERNAL_TESTING
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
#endif
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        return;
    }
    job.state = CjguiTextPreparationWorkerStateRunning;
    job.workerStartedMicros = cjgui_internal_renderer_owner_clock_ns() / UINT64_C(1000);
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiTextPreparationTestJobsStarted = CjguiSaturatingAddU64(
        gCjguiTextPreparationTestJobsStarted, 1);
#endif
    CjguiTextPreparationWorkerInput *input = job.input;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);

    CjguiPreparedTextNodeLayout *sourceLayout = nil;
    CjguiPreparedTextNodeLayout *painter = nil;
    CjguiTextRasterSourceCredential *credential = nil;
    NSRect coverage = NSZeroRect;
    NSSize extent = NSZeroSize;
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = nil;
    NSString *failure = @"textkit_worker_failed";
    uint64_t extentTrace = 0, sourceTrace = 0, painterTrace = 0;
    @autoreleasepool {
        @try {
            BOOL multiline = input.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
            // Multiline coverage is already determined by the node and its
            // clip. Its private TextKit layout supplies the real extent below.
            if (!multiline) {
                extentTrace = CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_BEGIN, 321, 0);
                extent = [input.body boundingRectWithSize:
                    NSMakeSize(NSWidth(input.textRect), CGFLOAT_MAX / 4.0)
                    options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                    attributes:input.extentAttributes].size;
                CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 321, extentTrace);
                extentTrace = 0;
            }
            if (!isfinite(extent.width) || !isfinite(extent.height) || extent.width < 0 || extent.height < 0) {
                failure = @"textkit_extent_invalid";
            } else {
                CJGuiInternalComposableSceneNode *snapshot = CjguiTextPreparationNodeSnapshot(input, extent);
                coverage = CjguiComposableTextTextureRectForNodeWithText(snapshot, input.body);
                tiles = CjguiPlanComposableTextTiles(
                    coverage, CjguiComposableTextNodeLayoutRect(snapshot), input.scale, &plannedBytes);
                sourceTrace = CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_BEGIN, 322, 0);
                sourceLayout = CjguiTextPreparationLayoutFromAttributedBody(input, input.sourceAttributedBody);
                if (!sourceLayout || !tiles.count || !plannedBytes) {
                    failure = @"textkit_source_or_tile_prepare_failed";
                } else {
                        credential = CjguiCreateTextRasterSourceCredentialWithAppearance(
                        snapshot, sourceLayout.storage, sourceLayout.layoutManager, sourceLayout.container,
                        nil, input.body, input.scale, coverage, tiles,
                        NSMakePoint(input.node.x, input.node.y), 0.0, 0, 0, input.appearanceName);
                    if (!credential) {
                        failure = @"textkit_source_credential_failed";
                    } else if (!CjguiTextPreparationForceCompleteLayout(sourceLayout)) {
                        failure = @"textkit_source_layout_incomplete";
                    } else {
                        CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 322, sourceTrace);
                        sourceTrace = 0;
                        painterTrace = CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_BEGIN, 323, 0);
                        painter = CjguiCreateSealedRasterLayout(credential);
                        if (!painter || !CjguiTextPreparationForceCompleteLayout(painter))
                            failure = @"textkit_painter_layout_incomplete";
                        else {
                            if (multiline) {
                                extent = [sourceLayout.layoutManager usedRectForTextContainer:sourceLayout.container].size;
                            }
                            failure = isfinite(extent.width) && isfinite(extent.height) &&
                                extent.width >= 0 && extent.height >= 0 ? @"none" : @"textkit_extent_invalid";
                        }
                    }
                }
            }
        } @catch (__unused NSException *exception) {
            failure = @"textkit_worker_exception";
        } @finally {
            CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 321, extentTrace);
            CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 322, sourceTrace);
            CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 323, painterTrace);
        }
    }
    uint64_t workerCompletedMicros = cjgui_internal_renderer_owner_clock_ns() / UINT64_C(1000);

#ifdef CJGUI_INTERNAL_TESTING
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestWeakSourceLayout = sourceLayout;
    gCjguiTextPreparationTestWeakPainter = painter;
    if (gCjguiTextPreparationTestPublicationGateClosed) {
        gCjguiTextPreparationTestWorkerAtPublicationGate = YES;
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
        while (gCjguiTextPreparationTestPublicationGateClosed)
            pthread_cond_wait(&gCjguiTextPreparationTestGateCondition,
                              &gCjguiTextPreparationWorkerLock);
        gCjguiTextPreparationTestWorkerAtPublicationGate = NO;
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
#endif

    // Retain only the immutable input for the terminal diagnostic record.
    CjguiTextPreparationWorkerInput *traceInput = input;
    // The autorelease pool is gone. Keep the reservation charged until all
    // worker-local graph references have either moved into the job or dropped.
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiTextPreparationTestJobsCompleted = CjguiSaturatingAddU64(
        gCjguiTextPreparationTestJobsCompleted, 1);
#endif
    if (job.cancelled || !job.consumerLive) {
        job.state = CjguiTextPreparationWorkerStateCancelled;
        job.input = nil;
        job.sourceLayout = nil;
        job.painter = nil;
        job.sourceCredential = nil;
        job.tiles = nil;
        input = nil;
        sourceLayout = nil;
        painter = nil;
        credential = nil;
        tiles = nil;
#ifdef CJGUI_INTERNAL_TESTING
        gCjguiTextPreparationTestDiscardedGraphsReleased =
            gCjguiTextPreparationTestWeakSourceLayout == nil &&
            gCjguiTextPreparationTestWeakPainter == nil;
#endif
        job.workerLive = NO;
        CjguiTextPreparationReleaseSlotLocked(job);
    } else if (![failure isEqualToString:@"none"]) {
        job.failure = failure;
        job.input = nil;
        input = nil;
        sourceLayout = nil;
        painter = nil;
        credential = nil;
        tiles = nil;
        job.workerLive = NO;
        job.state = CjguiTextPreparationWorkerStateFailed;
    } else {
        job.sourceLayout = sourceLayout;
        job.painter = painter;
        job.sourceCredential = credential;
        job.coverage = coverage;
        job.tiles = tiles;
        job.measuredExtent = extent;
        job.plannedBytes = plannedBytes;
        job.workerCompletedMicros = workerCompletedMicros;
        input = nil;
        sourceLayout = nil;
        painter = nil;
        credential = nil;
        tiles = nil;
        job.workerLive = NO;
        job.state = CjguiTextPreparationWorkerStateReady;
    }
#ifdef CJGUI_INTERNAL_TESTING
    pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
#endif
    CjguiTextPreparationWorkerState terminalState = job.state;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    CjguiSelectionBWorkerTrace(job, traceInput, CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, 324,
        (uint64_t)terminalState);
    // Actual completion/failure, after graph publication and workerLive=false,
    // wakes the retained mailbox instead of requiring owner-side polling.
    cjgui_internal_renderer_owner_notify_work();
}

#ifdef CJGUI_INTERNAL_TESTING
static void CjguiTextPreparationTestCloseWorkerGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestGateClosed = YES;
    gCjguiTextPreparationTestWorkerAtGate = NO;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
static BOOL CjguiTextPreparationTestWaitForWorkerGate(uint32_t timeoutMs) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeoutMs / 1000;
    deadline.tv_nsec += (long)(timeoutMs % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    int result = 0;
    while (!gCjguiTextPreparationTestWorkerAtGate && result == 0)
        result = pthread_cond_timedwait(&gCjguiTextPreparationTestGateCondition,
            &gCjguiTextPreparationWorkerLock, &deadline);
    BOOL reached = gCjguiTextPreparationTestWorkerAtGate;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return reached;
}
static void CjguiTextPreparationTestOpenWorkerGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestGateClosed = NO;
    pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
static BOOL CjguiTextPreparationTestWaitForFinished(uint32_t timeoutMs) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeoutMs / 1000;
    deadline.tv_nsec += (long)(timeoutMs % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    int result = 0;
    for (;;) {
        BOOL running = NO;
        for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++)
            running |= gCjguiTextPreparationWorkerSlots[index].workerLive;
        if (!running || result != 0) break;
        result = pthread_cond_timedwait(&gCjguiTextPreparationTestGateCondition,
            &gCjguiTextPreparationWorkerLock, &deadline);
    }
    BOOL finished = YES;
    for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++)
        finished &= !gCjguiTextPreparationWorkerSlots[index].workerLive;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return finished;
}
// Narrow test-only exports for managed cancellation tests. Production builds
// omit these symbols and the gate itself remains inert unless explicitly
// closed by an internal test.
void cjgui_internal_renderer_test_close_text_preparation_worker_gate(void) {
    CjguiTextPreparationTestCloseWorkerGate();
}
int32_t cjgui_internal_renderer_test_wait_for_text_preparation_worker_gate(uint32_t timeoutMs) {
    return CjguiTextPreparationTestWaitForWorkerGate(timeoutMs) ? 1 : 0;
}
void cjgui_internal_renderer_test_open_text_preparation_worker_gate(void) {
    CjguiTextPreparationTestOpenWorkerGate();
}
int32_t cjgui_internal_renderer_test_wait_for_text_preparation_finished(uint32_t timeoutMs) {
    return CjguiTextPreparationTestWaitForFinished(timeoutMs) ? 1 : 0;
}
static void CjguiTextPreparationTestClosePublicationGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestPublicationGateClosed = YES;
    gCjguiTextPreparationTestWorkerAtPublicationGate = NO;
    gCjguiTextPreparationTestWeakSourceLayout = nil;
    gCjguiTextPreparationTestWeakPainter = nil;
    gCjguiTextPreparationTestDiscardedGraphsReleased = NO;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
static BOOL CjguiTextPreparationTestWaitForPublicationGate(uint32_t timeoutMs) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeoutMs / 1000;
    deadline.tv_nsec += (long)(timeoutMs % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    int result = 0;
    while (!gCjguiTextPreparationTestWorkerAtPublicationGate && result == 0)
        result = pthread_cond_timedwait(&gCjguiTextPreparationTestGateCondition,
            &gCjguiTextPreparationWorkerLock, &deadline);
    BOOL reached = gCjguiTextPreparationTestWorkerAtPublicationGate;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return reached;
}
static void CjguiTextPreparationTestOpenPublicationGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestPublicationGateClosed = NO;
    pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
#endif

static BOOL CjguiTextPreparationRawGeometryVisible(CJGuiInternalComposableSceneNode *node) {
    if (!node) return NO;
    NSRect nodeRect = NSMakeRect(node.node.x, node.node.y,
        MAX(0.0, node.node.width), MAX(0.0, node.node.height));
    NSRect clip = node.geometry.clipCount == 0
        ? NSMakeRect(node.node.clipX, node.node.clipY,
            MAX(0.0, node.node.clipWidth), MAX(0.0, node.node.clipHeight))
        : CjguiComposableVisualClipBounds(node);
    NSRect rawVisual = NSOffsetRect(nodeRect, node.geometry.translateX, node.geometry.translateY);
    return !NSIsEmptyRect(NSIntersectionRect(rawVisual, clip));
}

static BOOL CjguiTextPreparationExtentMemoMatches(CJGuiInternalComposableSceneNode *node,
                                                   NSString *text) {
    if (!node || !text || !node.textMeasureValid) return NO;
    NSRect drawRect = NSInsetRect(NSMakeRect(0.0, 0.0, node.node.width, node.node.height), 7.0, 6.0);
    return node.textMeasuredWidth == NSWidth(drawRect) &&
        node.textMeasuredFontSize == node.node.fontSize &&
        node.textMeasuredLetterSpacing == node.node.letterSpacing &&
        node.textMeasuredLineHeight == node.node.lineHeightPoints &&
        node.textMeasuredFontWeight == node.node.fontWeight &&
        node.textMeasuredFontFamily == node.node.fontFamily &&
        node.textMeasuredNodeKind == node.node.nodeKind &&
        [node.textMeasuredSource isEqualToString:text];
}

static CjguiTextPreparationWorkerInput *CjguiCreateTextPreparationWorkerInput(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *preparation,
    CJGuiInternalComposableSceneNode *node, NSString *body, NSString *encodedRuns,
    uint64_t *outReservedBytes);

static BOOL CjguiTextPreparationInputMatches(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *preparation, CJGuiInternalComposableSceneNode *node,
    CjguiTextPreparationWorkerInput *input) {
    if (!ctx || !preparation || !node || !input || ctx.destroyed ||
        input.sessionToken != preparation.sessionToken ||
        input.sessionGeneration != ctx.sessionGeneration ||
        input.sessionGeneration != preparation.sessionGeneration ||
        input.preparationId != preparation.preparationId ||
        input.baseSceneVersion != preparation.baseSceneVersion ||
        input.projectionVersion != preparation.projectionVersion ||
        input.bindingEpoch != preparation.bindingEpoch ||
        input.nodeId != node.node.nodeId || input.nodeKind != node.node.nodeKind ||
        ![input.body isEqualToString:node.value] ||
        !NSEqualSizes(input.containerSize, (^{
            NSRect bounds = NSMakeRect(0, 0, node.node.width, node.node.height);
            CGFloat insetY = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
            NSSize size = NSInsetRect(bounds, 7.0, insetY).size;
            if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
                size.height = CGFLOAT_MAX;
            return size;
        })()) ||
        input.scale != preparation.scale) return NO;
    CjguiInternalRendererComposableNode inputNode = input.node;
    CjguiInternalRendererComposableNode currentNode = node.node;
    CjguiInternalRendererComposableGeometry inputGeometry = input.geometry;
    CjguiInternalRendererComposableGeometry currentGeometry = node.geometry;
    if (memcmp(&inputNode, &currentNode, sizeof(inputNode)) != 0 ||
        memcmp(&inputGeometry, &currentGeometry, sizeof(inputGeometry)) != 0) return NO;
    return YES;
}

static void CjguiCancelTextPreparationWorker(CjguiComposablePreparation *preparation) {
    if (!preparation) return;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    CjguiTextPreparationRemoveWaiterLocked(preparation);
    preparation.textLayoutPendingInput = nil;
    preparation.textLayoutPendingBytes = 0;
    CjguiTextPreparationWorkerJob *job = preparation.textLayoutJob;
    if (job) {
        job.cancelled = YES;
        job.consumerLive = NO;
        if (!job.workerLive) {
            job.state = CjguiTextPreparationWorkerStateCancelled;
            CjguiTextPreparationReleaseSlotLocked(job);
            preparation.textLayoutJob = nil;
        }
    }
    preparation.textLayoutAdmissionState = CjguiTextPreparationAdmissionNotAdmitted;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}

static CjguiInternalRendererStatus CjguiStartOrAdoptColdTextLayout(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *preparation,
    CJGuiInternalComposableSceneNode *node, NSString *text, NSString *desiredRuns,
    BOOL *outHandled) {
    if (outHandled) *outHandled = NO;
    if (!ctx || !preparation || !node || !text || !outHandled ||
        node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || text.length < 1024)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (!CjguiTextPreparationRawGeometryVisible(node)) return CJGUI_INTERNAL_RENDERER_OK;
    *outHandled = YES;
    if (text.length > CjguiTextPreparationWorkerMaxUtf16Length ||
        !CjguiTextPreparationRawGeometryVisible(node))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;

    CjguiTextPreparationWorkerJob *job = preparation.textLayoutJob;
    if (!job) {
        uint64_t reservedBytes = preparation.textLayoutPendingBytes;
        CjguiTextPreparationWorkerInput *input = preparation.textLayoutPendingInput;
        if (!input) input = CjguiCreateTextPreparationWorkerInput(
            ctx, preparation, node, text, desiredRuns, &reservedBytes);
        if (!input || !reservedBytes)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiTextPreparationAdmission admission = CjguiTextPreparationAdmissionNotAdmitted;
        job = CjguiTextPreparationReserve(preparation, reservedBytes, &admission);
        if (!job) {
            if (admission == CjguiTextPreparationAdmissionWaiting) {
                preparation.textLayoutPendingInput = input;
                preparation.textLayoutPendingBytes = reservedBytes;
            }
            return admission == CjguiTextPreparationAdmissionWaiting
                ? CJGUI_INTERNAL_RENDERER_OK
                : CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        }
        preparation.textLayoutPendingInput = nil;
        preparation.textLayoutPendingBytes = 0;
        pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
        job.input = input;
        job.workerLive = YES;
        job.traceOwnerTurn = CjguiOwnerTraceCurrentTurn();
        preparation.textLayoutJob = job;
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, 320, reservedBytes);
        dispatch_async(CjguiTextPreparationWorkerQueue(), ^{
            CjguiRunTextPreparationWorker(job);
        });
        return CJGUI_INTERNAL_RENDERER_OK;
    }

    CjguiTextPreparationWorkerInput *input = nil;
    CjguiPreparedTextNodeLayout *sourceLayout = nil;
    CjguiPreparedTextNodeLayout *painter = nil;
    CjguiTextRasterSourceCredential *credential = nil;
    NSRect coverage = NSZeroRect;
    NSArray<NSValue *> *tiles = nil;
    NSSize extent = NSZeroSize;
    uint64_t plannedBytes = 0;
    NSString *failure = nil;
    CjguiTextPreparationWorkerState state;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    state = job.state;
    if (job.workerLive || state == CjguiTextPreparationWorkerStateQueued ||
        state == CjguiTextPreparationWorkerStateRunning) {
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    input = job.input;
    sourceLayout = job.sourceLayout;
    painter = job.painter;
    credential = job.sourceCredential;
    coverage = job.coverage;
    tiles = job.tiles;
    extent = job.measuredExtent;
    plannedBytes = job.plannedBytes;
    failure = job.failure;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);

    if (!CjguiTextPreparationInputMatches(ctx, preparation, node, input)) {
        CjguiCancelTextPreparationWorker(preparation);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (state != CjguiTextPreparationWorkerStateReady || !sourceLayout || !painter ||
        !credential || !tiles.count || !plannedBytes || !isfinite(extent.height) ||
        (failure && failure.length)) {
        CjguiCancelTextPreparationWorker(preparation);
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }

    // This is the sole graph ownership transfer. The worker has published only
    // after its autorelease pool drained and workerLive became false.
    sourceLayout.positionLease = ++gCjguiNextPreparedTextPositionLease;
    sourceLayout.diagnosticSession = ctx;
    painter.positionLease = ++gCjguiNextPreparedTextPositionLease;
    painter.diagnosticSession = ctx;
    ctx.positionPrepareCount = CjguiSaturatingAddU64(ctx.positionPrepareCount, 1);
    node.textMeasuredSource = text;
    node.textMeasuredWidth = NSWidth(input.textRect);
    node.textMeasuredFontSize = node.node.fontSize;
    node.textMeasuredLetterSpacing = node.node.letterSpacing;
    node.textMeasuredLineHeight = node.node.lineHeightPoints;
    node.textMeasuredFontWeight = node.node.fontWeight;
    node.textMeasuredFontFamily = node.node.fontFamily;
    node.textMeasuredNodeKind = node.node.nodeKind;
    node.textMeasuredExtent = extent;
    node.textMeasureValid = YES;

    preparation.text = text;
    preparation.coverage = coverage;
    preparation.tiles = tiles;
    preparation.plannedBytes = plannedBytes;
    preparation.key = CjguiComposableTextTextureKey(node, preparation.scale,
        preparation.scale, text, coverage);
    preparation.sourceLayout = sourceLayout;
    preparation.painter = painter;
