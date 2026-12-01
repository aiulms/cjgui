// Accepted accessibility graph publication, routing and notifications.

- (NSArray<CJGuiInternalComposableAccessibilityAction *> *)accessibilityActions {
    return self.accessibilityProjection.actions;
}
- (NSDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *)accessibilityActionsByIdentity {
    return self.accessibilityProjection.actionsByIdentity;
}
- (NSArray<CJGuiInternalComposableAccessibilityAction *> *)accessibilityRoots {
    return self.accessibilityProjection.roots;
}

- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSString *)accessibilityLabel { return @"CJGUI composable scene"; }
- (NSArray<id> *)accessibilityChildren { return self.accessibilityRoots; }
// A client asking the application "what is focused" must receive the node the platform text adapter
// actually owns. Node-level focus already proves the real adapter (`accessibilityNodeIsFocused:` ->
// `CjguiInputProxyIsFirstResponder(self)`); answering the window instead was the only reason the
// ordinary-input gate read as "the text adapter did not take real keyboard focus".
- (id)accessibilityFocusedUIElement {
    for (CJGuiInternalComposableAccessibilityAction *action in self.accessibilityActions) {
        if (action.accessibilityFocused) return action;
    }
    return self;
}
- (void)reconcileAccessibilityActions {
    // A plain NSView initializer can precede a session attachment. Publish
    // the first accepted graph even when no AppKit input host was constructed.
    if (!self.accessibilityProjection) self.accessibilityProjection = [CjguiMacAccessibilityProjection new];
    // One accepted projection owns one bounded AX graph. The map is per
    // window/overlay, so a wrapper cannot cross windows. Its binding key
    // includes the Cangjie operation target; a rebind retires the old object
    // even if nodeId/resourceId/kind happen to remain equal.
    NSMutableDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *nextByKey =
        [NSMutableDictionary dictionary];
    NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *next = [NSMutableArray array];
    NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *roots = [NSMutableArray array];
    NSMutableArray<NSNumber *> *ends = [NSMutableArray array];
    NSMutableArray<id> *ancestors = [NSMutableArray array];
    NSMutableDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *rows = [NSMutableDictionary dictionary];
    NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *valueChanges = [NSMutableArray array];
    BOOL structureChanged = self.accessibilityActions.count == 0 && self.nodes.count > 0;
    NSUInteger index = 0;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        while (ends.count > 0 && index >= ends.lastObject.unsignedIntegerValue) {
            [ends removeLastObject]; [ancestors removeLastObject];
        }
        CJGuiInternalComposableAccessibilityAction *parent = nil;
        if (ancestors.count > 0 && ancestors.lastObject != [NSNull null]) parent = ancestors.lastObject;
        BOOL visible = node.node.width > 0 && node.node.height > 0 &&
            node.node.clipWidth > 0 && node.node.clipHeight > 0;
        if (visible && CjguiComposableNodeIsAccessibilityElement(node)) {
            NSString *binding = node.semanticBindingKey.length > 0 ? node.semanticBindingKey : (node.semanticId ?: @"");
            NSString *key = [NSString stringWithFormat:@"%llu/%lld/%u/%lld/%lu:%@",
                (unsigned long long)node.node.nodeId, (long long)node.node.resourceId,
                node.node.nodeKind, (long long)node.node.semanticIncarnation,
                (unsigned long)binding.length, binding];
            // Duplicate identities in one malformed projection must not alias
            // one mutable AX object. The second remains a separate ephemeral
            // element and cannot retarget an earlier reference.
            if (nextByKey[key]) key = [key stringByAppendingFormat:@"#%lu", (unsigned long)index];
            CJGuiInternalComposableAccessibilityAction *action = self.accessibilityActionsByIdentity[key];
            Class actionClass = [CJGuiInternalComposableAccessibilityAction class];
            if (node.node.semanticRole == 5) {
                actionClass = [CJGuiInternalComposableAccessibilityRowAction class];
            } else if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ||
                       node.node.semanticRole == 3) {
                actionClass = [CJGuiInternalComposableAccessibilityScrollAreaView class];
            } else if (CjguiComposableNodeIsTextInput(node.node.nodeKind)) {
                actionClass = [CJGuiInternalComposableAccessibilityTextAction class];
            }
            // The cache key excludes semanticRole: a stable node identity may
            // change role, and the optional AX getters are class capabilities.
            if (action && ![action isMemberOfClass:actionClass]) {
                structureChanged = YES;
                action = nil;
            }
            if (!action) {
                action = [[actionClass alloc] initWithOverlay:self node:node];
                structureChanged = YES;
            } else {
                CjguiInternalRendererComposableNode prior = action.node.node;
                CjguiInternalRendererComposableNode current = node.node;
                if (prior.x != current.x || prior.y != current.y || prior.width != current.width ||
                    prior.height != current.height || prior.clipX != current.clipX || prior.clipY != current.clipY ||
                    prior.clipWidth != current.clipWidth || prior.clipHeight != current.clipHeight ||
                    prior.semanticRole != current.semanticRole ||
                    !CjguiAccessibilitySameText(action.node.semanticRowKey, node.semanticRowKey) ||
                    !CjguiAccessibilitySameText(action.node.semanticParentRowKey, node.semanticParentRowKey)) {
                    structureChanged = YES;
                }
                if (!CjguiAccessibilitySameText(action.node.value, node.value) ||
                    !CjguiAccessibilitySameText(action.node.label, node.label) ||
                    !CjguiAccessibilitySameText(action.node.semanticLabel, node.semanticLabel) ||
                    !CjguiAccessibilitySameText(action.node.semanticHelp, node.semanticHelp) ||
                    prior.semanticState != current.semanticState || prior.semanticLevel != current.semanticLevel ||
                    prior.tabSelected != current.tabSelected || prior.isReadOnly != current.isReadOnly ||
                    prior.pointerControlMinimum != current.pointerControlMinimum ||
                    prior.pointerControlMaximum != current.pointerControlMaximum ||
                    prior.scrollProjectionPresent != current.scrollProjectionPresent ||
                    prior.scrollRangePresent != current.scrollRangePresent ||
                    prior.scrollOffset != current.scrollOffset ||
                    prior.scrollMinimum != current.scrollMinimum ||
                    prior.scrollMaximum != current.scrollMaximum ||
                    prior.scrollContentExtent != current.scrollContentExtent ||
                    prior.scrollViewportExtent != current.scrollViewportExtent ||
                    prior.isInteractive != current.isInteractive) {
                    [valueChanges addObject:action];
                }
            }
            action.identityKey = key;
            action.node = node;
            [action.semanticChildren removeAllObjects];
            // Tree row parent keys are logical, not layout indices. Missing
            // virtual ancestors remain under the outline until revealed.
            if (node.node.semanticRole == 5 && node.semanticParentRowKey.length > 0) {
                CJGuiInternalComposableAccessibilityAction *outline = nil;
                for (NSInteger depth = (NSInteger)ancestors.count - 1; depth >= 0; depth--) {
                    id candidate = ancestors[(NSUInteger)depth];
                    if (candidate != [NSNull null] &&
                        ((CJGuiInternalComposableAccessibilityAction *)candidate).node.node.semanticRole == 4) {
                        outline = candidate; break;
                    }
                }
                if (outline) {
                    NSString *parentKey = [NSString stringWithFormat:@"%@/%@", outline.identityKey, node.semanticParentRowKey];
                    parent = rows[parentKey] ?: outline;
                }
            }
            if (node.node.semanticRole == 5 && node.semanticRowKey.length > 0) {
                CJGuiInternalComposableAccessibilityAction *outline = nil;
                for (NSInteger depth = (NSInteger)ancestors.count - 1; depth >= 0; depth--) {
                    id candidate = ancestors[(NSUInteger)depth];
                    if (candidate != [NSNull null] &&
                        ((CJGuiInternalComposableAccessibilityAction *)candidate).node.node.semanticRole == 4) {
                        outline = candidate; break;
                    }
                }
                if (outline) rows[[NSString stringWithFormat:@"%@/%@", outline.identityKey, node.semanticRowKey]] = action;
            }
            if (action.semanticParent != parent) structureChanged = YES;
            action.semanticParent = parent;
            if (parent) [parent.semanticChildren addObject:action]; else [roots addObject:action];
            nextByKey[key] = action;
            [next addObject:action];
        }
        NSUInteger subtree = node.node.effectGroupSubtreeCount;
        if (subtree > 1 && subtree <= self.nodes.count - index) {
            [ends addObject:@(index + subtree)];
            [ancestors addObject:next.count > 0 && next.lastObject.node == node ? next.lastObject :
                (parent ?: (id)[NSNull null])];
        }
        index++;
    }
    if (next.count != self.accessibilityActions.count) structureChanged = YES;
    if (!structureChanged) {
        for (NSUInteger i = 0; i < next.count; i++) {
            if (next[i] != self.accessibilityActions[i]) { structureChanged = YES; break; }
        }
    }
    for (CJGuiInternalComposableAccessibilityAction *old in self.accessibilityActions) {
        if (nextByKey[old.identityKey] != old) {
            if ([old isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) {
                [(CJGuiInternalComposableAccessibilityScrollAreaView *)old cancelScrollGesture];
                [(CJGuiInternalComposableAccessibilityScrollAreaView *)old removeFromSuperview];
            }
            old.node = nil;
            old.semanticParent = nil;
            [old.semanticChildren removeAllObjects];
        }
    }
    [self.accessibilityProjection publishActions:next byIdentity:nextByKey roots:roots];
    // The scroll proxy exists only as the platform scroll surface for an
    // accepted viewport; mouse input and drawing stay with the overlay.
    for (id action in next) {
        if (![action isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) continue;
        CJGuiInternalComposableAccessibilityScrollAreaView *area =
            (CJGuiInternalComposableAccessibilityScrollAreaView *)action;
        if (area.superview != self) {
            [self addSubview:area positioned:NSWindowBelow relativeTo:nil];
        }
        [area syncAcceptedScrollFacts];
    }
    if (structureChanged) {
        NSAccessibilityPostNotification(self, NSAccessibilityLayoutChangedNotification);
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableAccessibilityNotificationCount += 1;
#endif
    }
    for (CJGuiInternalComposableAccessibilityAction *action in valueChanges) {
        NSAccessibilityPostNotification(action, NSAccessibilityValueChangedNotification);
        if ([action isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) {
            [(CJGuiInternalComposableAccessibilityScrollAreaView *)action notifyScrollValueChanged];
        }
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableAccessibilityNotificationCount += 1;
#endif
    }
}
- (CJGuiInternalComposableSceneNode *)accessibilityLiveNodeForNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node) return nil;
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == node.node.nodeId && candidate.node.resourceId == node.node.resourceId &&
            candidate.node.nodeKind == node.node.nodeKind &&
            candidate.node.projectionVersion == node.node.projectionVersion &&
            CjguiComposableNodeIsAccessibilityElement(candidate)) {
            return candidate;
        }
    }
    return nil;
}
- (BOOL)accessibilityNodeIsInCurrentScope:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live) return NO;
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    return !active || active.node.inputScope == 0 || live.node.inputScope == active.node.inputScope;
}
- (BOOL)accessibilityNodeIsActionable:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    // A disabled accepted node (semanticState bit 8) is not actionable: it must
    // neither advertise nor perform a write action, matching the owner refusal
    // and the enabled projection. Read-only text stays non-actionable here as
    // before; its focus/selection/copy run through the focused-text paths.
    if (!live || live.node.isInteractive == 0 || live.node.isReadOnly != 0 ||
        (live.node.semanticState & 8u) != 0) return NO;
    uint32_t kind = live.node.nodeKind;
    // A tab TITLE is actionable exactly like a button: AXPress enqueues the same
    // generic ACTIVATE interaction, and Cangjie decides whether it selects a page.
    // Leaving it out here made the action invisible to an accessibility client
    // even though accessibilityPerformPressForNode already accepted the kind.
    if (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER &&
        !CjguiComposableNodeIsTextInput(kind)) return NO;
    // Modal focus is established by the Cangjie layer owner when its scene is
    // committed. An AX action may not bypass that visible input boundary to
    // operate a covered base-layer control.
    return [self accessibilityNodeIsInCurrentScope:live];
}
- (BOOL)accessibilityNodeIsFocused:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live) return NO;
    BOOL isActive = live.node.nodeId == self.activeNodeId && live.node.resourceId == self.activeNodeResourceId &&
        live.node.nodeKind == self.activeNodeKind && live.node.projectionVersion == self.activeProjectionVersion;
    if (!isActive) return NO;
    if (CjguiComposableNodeIsTextInput(live.node.nodeKind)) return CjguiInputProxyIsFirstResponder(self);
    // A plain TEXT fragment can become the installed platform input owner
    // through the common selection transfer. Its semantic kind stays TEXT;
    // focus follows the actual activated receipt and host, not the source
    // mirror that may be hidden. Mere pointer interactivity is insufficient.
    if (live.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        CjguiInstalledRangeBasisMatchesActual(self.session, self)) return YES;
    return self.window.firstResponder == self;
}
- (NSString *)accessibilityCurrentTextForNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live) return @"";
    if ([self accessibilityNodeIsFocused:live]) return self.inputProxy.string ?: @"";
    return live.value ?: @"";
}
- (BOOL)accessibilityPerformPressForNode:(CJGuiInternalComposableSceneNode *)node {
    if (getenv("CJGUI_AX_TRACE")) {
        fprintf(stderr, "CJGUI_AX_TRACE action=press arrival requested=%s\n",
            node.semanticId.UTF8String ?: "");
    }
    if (self.session.physicalProducerDepth) self.session.physicalProducerContaminated=YES;
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live || ![self accessibilityNodeIsActionable:live]) {
        if (getenv("CJGUI_AX_TRACE")) {
            fprintf(stderr, "CJGUI_AX_TRACE action=press rejected requested=%s live=%s\n",
                node.semanticId.UTF8String ?: "", live.semanticId.UTF8String ?: "");
        }
        return NO;
    }
    uint32_t kind = live.node.nodeKind;
    // A tab TITLE is actionable exactly like a button: the press enqueues the
    // generic ACTIVATE interaction and Cangjie decides whether it selects a page.
    // The kind gate runs BEFORE any "accepted" trace: a slider/text-input node is
    // actionable for AXValue but not for AXPress, and reporting acceptance here
    // made a refused press look delivered.
    if (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) {
        if (getenv("CJGUI_AX_TRACE")) {
            fprintf(stderr, "CJGUI_AX_TRACE action=press rejected reason=kind target=%s kind=%u\n",
                live.semanticId.UTF8String ?: "", (unsigned)kind);
        }
        return NO;
    }
    if (getenv("CJGUI_AX_TRACE")) {
        fprintf(stderr, "CJGUI_AX_TRACE action=press admitted target=%s kind=%u index=%llu\n",
            live.semanticId.UTF8String ?: "", (unsigned)kind, (unsigned long long)live.index);
    }
    BOOL ownsInputTrace = CjguiInputTraceEnabled() && gCjguiInputTraceDepth == 0;
    CjguiInternalInputTrace previousInputTrace = {0};
    if (ownsInputTrace) previousInputTrace = CjguiInputTraceEnter(
        CjguiInputTraceNew(self.session, 2));
    @try {
    NSUInteger firstPendingIndex = self.session.pendingInteractions.count;
    // This is the actual AX action's FOCUS/ACTIVATE identity, not a pointer
    // gesture. Capture its declared text source before focus leaves A; the
    // existing activation-pair nonce and command admission remain authoritative.
    uint64_t actionSequence = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        self.session.nextActivationPairNonce != UINT64_MAX ? self.session.nextActivationPairNonce + 1 : 0;
    if (actionSequence) CjguiCaptureDeclaredCommandTextContext(self.session,live,actionSequence,
        CjguiCommandProducerActualAXPair,"AXPRESS","new_command_AXPress");
    CjguiCommandTextContext *command = actionSequence ? self.session.commandTextContext : nil;
    @try { [self focusNode:live enqueue:YES]; }
    @finally { if (command && self.session.commandTextContext == command) command.capturingFocus = NO; }
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        NSString *next = [live.value isEqualToString:@"true"] ? @"false" : @"true";
        BOOL queued = CjguiEnqueueComposableInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, live.index, next, NSMakeRange(0, 0));
        if (queued) CjguiStampActualActivationPair(self.session, firstPendingIndex);
        if (getenv("CJGUI_AX_TRACE")) {
            fprintf(stderr, "CJGUI_AX_TRACE action=press result target=%s kind=%u queued=%d\n",
                live.semanticId.UTF8String ?: "", (unsigned)kind, queued ? 1 : 0);
        }
        return queued;
    }
    BOOL queued = CjguiEnqueueComposableInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, live.index, @"", NSMakeRange(0, 0));
    if (queued) CjguiStampActualActivationPair(self.session, firstPendingIndex);
    CJGuiInternalQueuedInteraction *actual = queued ? self.session.pendingInteractions.lastObject : nil;
    if (command && command == self.session.commandTextContext && command.valid) {
        BOOL exactPair = actual.bindingEpoch == 0 && actual.activationPrefix.bindingEpoch != 0 &&
            actual.activationPrefix.bindingEpoch == self.session.ownedTextSessionBindingEpoch &&
            actual.activationPrefix.nonce == actionSequence &&
            actual.activationPrefix.memberCount == 2 && actual.activationPrefix.ordinal == 2 &&
            actual.activationPrefix.memberKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE;
        command.activated = exactPair;
        if (exactPair && CjguiCommandContextOwnsResidentSource(self.session,NO)) {
            command.originalActivation=actual;
            command.actualActivationPrefix = actual.activationPrefix;
            actual.commandSource = command.origin; actual.commandFocusScope = command.focusScope;
            actual.commandTextContext = command; actual.commandSourceWasKeyWindow = command.wasKeyWindow;
            actual.commandCaretSource = command.source;
        } else CjguiRetireCommandTextContext(self.session,"AXPress_source_or_actual_pair_invalid");
    }
    if (getenv("CJGUI_AX_TRACE")) {
        fprintf(stderr, "CJGUI_AX_TRACE action=press result target=%s kind=%u queued=%d\n",
            live.semanticId.UTF8String ?: "", (unsigned)kind, queued ? 1 : 0);
    }
    return queued;
    } @finally { if (ownsInputTrace) CjguiInputTraceLeave(previousInputTrace); }
}
- (BOOL)accessibilityAdjustSliderForNode:(CJGuiInternalComposableSceneNode *)node increment:(BOOL)increment {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live || live.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER ||
        ![self accessibilityNodeIsActionable:live]) return NO;
    // Same accepted identity, scope and FIFO as a keyboard arrow. Only the
    // Cangjie owner applies the declared step/bounds and publishes a new value.
    [self focusNode:live enqueue:YES];
    return CjguiEnqueueComposableInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
        live.index, increment ? @"right" : @"left", NSMakeRange(0, 0));
}
- (BOOL)accessibilityScrollNodeIsAdmitted:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    return self.session && !self.session.destroyed && live && live.node.isInteractive != 0 &&
        live.node.scrollProjectionPresent != 0 && live.node.scrollRangePresent != 0 &&
        live.node.scrollMaximum > live.node.scrollMinimum &&
        [self accessibilityNodeIsInCurrentScope:live];
}
- (BOOL)accessibilityEnqueueScrollDelta:(double)delta forNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (![self accessibilityScrollNodeIsAdmitted:live] || !isfinite(delta) || delta == 0) return NO;
    if (delta > 1000000) delta = 1000000;
    if (delta < -1000000) delta = -1000000;
    NSString *payload = [NSString stringWithFormat:@"cjgui-wheel-v1|0|%.17f|1|0|0", (double)delta];
    return CjguiEnqueueComposableInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL, live.index, payload, NSMakeRange(0, 0));
}
- (BOOL)accessibilityScrollNodeByPage:(CJGuiInternalComposableSceneNode *)node direction:(NSInteger)direction {
    return [self accessibilityScrollNode:node direction:direction page:YES];
}
- (BOOL)accessibilityScrollNode:(CJGuiInternalComposableSceneNode *)node direction:(NSInteger)direction page:(BOOL)page {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (![self accessibilityScrollNodeIsAdmitted:live]) return NO;
    int64_t step = page ? (live.node.scrollViewportExtent > 0 ? live.node.scrollViewportExtent : 40) : 40;
    int64_t current = live.node.scrollOffset;
    int64_t target = direction > 0 ? current + step : current - step;
    if (target < live.node.scrollMinimum) target = live.node.scrollMinimum;
    if (target > live.node.scrollMaximum) target = live.node.scrollMaximum;
    if (target == current) return NO;
    // A positive wheel deltaY moves toward the document head, so a forward page
    // (larger offset) enters the same precise-wheel FIFO as a negative delta.
    return [self accessibilityEnqueueScrollDelta:current - target forNode:live];
}
- (BOOL)accessibilitySetScrollBarFraction:(id)fraction forNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (![self accessibilityScrollNodeIsAdmitted:live]) return NO;
    double value = 0.0;
    if ([fraction isKindOfClass:[NSNumber class]]) value = [fraction doubleValue];
    else if ([fraction isKindOfClass:[NSString class]]) value = [(NSString *)fraction doubleValue];
    else return NO;
    if (!isfinite(value)) return NO;
    value = MAX(0.0, MIN(1.0, value));
    int64_t span = live.node.scrollMaximum - live.node.scrollMinimum;
    if (span <= 0) return NO;
    int64_t target = live.node.scrollMinimum + (int64_t)llround(value * (double)span);
    if (target < live.node.scrollMinimum) target = live.node.scrollMinimum;
    if (target > live.node.scrollMaximum) target = live.node.scrollMaximum;
    if (target == live.node.scrollOffset) return NO;
    // The scroller value is only a request over the accepted facts; the
    // Cangjie viewport clamps and publishes the next accepted offset.
    return [self accessibilityEnqueueScrollDelta:live.node.scrollOffset - target forNode:live];
}
// AXValue writes have several silent refusals (composition in flight, source
// selection owned elsewhere, delegate veto, unchanged text, non-text kind).
// Without a named exit an external client sees "success" from
// AXUIElementSetAttributeValue while no owner write happened.
static void CjguiAxTraceSetValue(NSString *semanticId, const char *reason) {
    if (getenv("CJGUI_AX_TRACE")) {
        fprintf(stderr, "CJGUI_AX_TRACE action=setValue reason=%s target=%s\n", reason,
            semanticId.UTF8String ?: "");
    }
}
- (void)accessibilitySetValue:(id)value forNode:(CJGuiInternalComposableSceneNode *)node {
    CjguiAxTraceSetValue(node.semanticId, "arrival");
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live || ![self accessibilityNodeIsActionable:live]) {
        CjguiAxTraceSetValue(node.semanticId, "rejected_not_actionable");
        return;
    }
    if (live.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        BOOL enabled = [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : [value isEqual:@"true"];
        BOOL queued = CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED,
                                                live.index, enabled ? @"true" : @"false", NSMakeRange(0, 0));
        CjguiAxTraceSetValue(live.semanticId, queued ? "queued_boolean" : "rejected_enqueue_boolean");
    } else if (CjguiComposableNodeIsTextInput(live.node.nodeKind) && [value isKindOfClass:[NSString class]]) {
        if (self.inputProxy.hasMarkedText || self.compositionTerminalInFlight ||
            CjguiRefuseSourceSelectionInput(self.session, @"accessibility_replace")) {
            CjguiAxTraceSetValue(live.semanticId, "rejected_composition_or_source_selection");
            return;
        }
        if (self.session.rangeTextEditDeltaDeliveryEnabled) {
            // Use the ordinary delegate capture/notification path so an owned
            // bounded mirror receives its real range edit. A full-value-only
            // event is deliberately not an owner write on that seam.
            [self focusNode:live enqueue:NO];
            NSString *before = self.inputProxy.string ?: @"";
            NSString *after = (NSString *)value;
            if ([before isEqualToString:after]) {
                CjguiAxTraceSetValue(live.semanticId, "noop_unchanged");
                return;
            }
            NSRange removed = NSMakeRange(0,before.length), inserted = NSMakeRange(0,after.length);
            (void)CjguiExternalReplacementRange(before,after,&removed,&inserted);
            NSString *replacement = [after substringWithRange:inserted];
            if (![self.inputProxy shouldChangeTextInRange:removed replacementString:replacement]) {
                CjguiAxTraceSetValue(live.semanticId, "rejected_delegate");
                return;
            }
            [self.inputProxy.textStorage replaceCharactersInRange:removed withString:replacement];
            self.inputProxy.selectedRange = NSMakeRange(removed.location+replacement.length,0);
            [self.inputProxy didChangeText];
            CjguiAxTraceSetValue(live.semanticId, "delivered_range_edit");
            return;
        }
        [self setText:(NSString *)value forNode:live];
        [self postAccessibilityValueChangedForNode:live];
        [self postAccessibilitySelectionChangedForNode:live];
        CjguiAxTraceSetValue(live.semanticId, "delivered_set_text");
    } else {
        CjguiAxTraceSetValue(live.semanticId, "rejected_kind_or_value");
    }
}
- (void)accessibilitySetSelectedTextRange:(NSRange)range forNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableSceneNode *live = [self accessibilityLiveNodeForNode:node];
    if (!live || !CjguiComposableNodeIsTextInput(live.node.nodeKind) || live.node.isInteractive == 0 ||
        ![self accessibilityNodeIsInCurrentScope:live]) return;
    [self focusNode:live enqueue:NO];
    self.inputProxy.selectedRange = CjguiComposedSelection(self.inputProxy.string, range.location, NSMaxRange(range));
    [self refreshGpuTextForActiveInput];
    (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
                                            live.index, @"", self.inputProxy.selectedRange);
    [self postAccessibilitySelectionChangedForNode:live];
}
- (CJGuiInternalComposableAccessibilityAction *)accessibilityActionForNode:(CJGuiInternalComposableSceneNode *)node {
    for (CJGuiInternalComposableAccessibilityAction *action in self.accessibilityActions) {
        if ([self accessibilityLiveNodeForNode:action.node] == node) return action;
    }
    return nil;
}
- (void)postAccessibilityValueChangedForNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableAccessibilityAction *action = [self accessibilityActionForNode:node];
    if (action) {
        NSAccessibilityPostNotification(action, NSAccessibilityValueChangedNotification);
        if ([action isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) {
            [(CJGuiInternalComposableAccessibilityScrollAreaView *)action notifyScrollValueChanged];
        }
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableAccessibilityNotificationCount += 1;
#endif
    }
}
- (void)postAccessibilitySelectionChangedForNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableAccessibilityAction *action = [self accessibilityActionForNode:node];
    if (action) {
        NSAccessibilityPostNotification(action, NSAccessibilitySelectedTextChangedNotification);
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableAccessibilityNotificationCount += 1;
#endif
    }
}
- (void)postAccessibilityFocusChangedForNode:(CJGuiInternalComposableSceneNode *)node {
    CJGuiInternalComposableAccessibilityAction *action = [self accessibilityActionForNode:node];
    if (action) NSAccessibilityPostNotification(action, NSAccessibilityFocusedUIElementChangedNotification);
    else NSAccessibilityPostNotification(self, NSAccessibilityFocusedUIElementChangedNotification);
#ifdef CJGUI_INTERNAL_TESTING
    self.session.testComposableAccessibilityNotificationCount += 1;
#endif
}
