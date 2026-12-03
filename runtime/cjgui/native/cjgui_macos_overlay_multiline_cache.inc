- (NSString *)multilineLayoutIdentityForNode:(CJGuiInternalComposableSceneNode *)node {
    return [NSString stringWithFormat:@"%llu:%lld:%u",
            node.node.nodeId, node.node.resourceId, node.node.nodeKind];
}
- (NSString *)multilineLayoutCacheKeyForNode:(CJGuiInternalComposableSceneNode *)node
                                        value:(NSString *)value
                                 contentWidth:(CGFloat)contentWidth {
    CjguiInternalRendererComposableNode style = node.node;
    (void)value;
    // Cache ownership follows the stable component identity and layout
    // inputs, not a complete text snapshot. A new projection value is
    // applied to the retained NSTextStorage below; including the full value
    // here used to retain a history of whole documents and rebuild TextKit on
    // every sparse external replacement.
    //
    // `textAlpha` is deliberately absent: it is the DYNAMIC paint multiplier
    // applied once at encode time (CjguiEncodeMetalTexture), never a glyph or
    // style-owned colour. Baking it into this key used to rebuild the retained
    // TextKit graph on every opacity frame even though no glyph pixel changes.
    return [NSString stringWithFormat:@"%@:%.17g:%.17g:%u:%u:%.3f:%.3f:%.3f:%.17g:%.17g",
            [self multilineLayoutIdentityForNode:node],
            contentWidth, style.fontSize, style.fontWeight, style.fontFamily,
            style.textRed, style.textGreen, style.textBlue, style.letterSpacing, style.lineHeightPoints];
}
- (NSString *)activeTextLayoutSignatureForNode:(CJGuiInternalComposableSceneNode *)node contentWidth:(CGFloat)contentWidth {
    CjguiInternalRendererComposableNode value = node.node;
    // Glyph layout depends on the static colour channels (a real colour change
    // is a different glyph appearance) but NOT on `textAlpha`. The dynamic
    // alpha is a per-draw multiplier on the cached texture, so including it
    // here forced a full re-layout/re-raster/re-upload for a pure opacity
    // animation and, worse, baked the multiplier into the glyph pixels once
    // more (double multiplication at encode time).
    return [NSString stringWithFormat:@"%llu:%lld:%u:%.17g:%.17g:%u:%u:%.3f:%.3f:%.3f:%.17g:%.17g",
            value.nodeId, value.resourceId, value.nodeKind, contentWidth, value.fontSize,
            value.fontWeight, value.fontFamily, value.textRed, value.textGreen, value.textBlue,
            value.letterSpacing, value.lineHeightPoints];
}
- (NSString *)activeTextAttributeSignatureForNode:(CJGuiInternalComposableSceneNode *)node {
    CjguiInternalRendererComposableNode value = node.node;
    // Attribute-affecting fields only (font and static colour). The dynamic
    // `textAlpha` never enters this signature, so a pure opacity change cannot
    // trigger a whole-document `setAttributes:` rewrite. Style runs keep their
    // own style-owned colour/alpha and are tracked by their runs signature.
    return [NSString stringWithFormat:@"%llu:%lld:%u:%.17g:%u:%u:%.3f:%.3f:%.3f:%.17g:%.17g",
            value.nodeId, value.resourceId, value.nodeKind, value.fontSize,
            value.fontWeight, value.fontFamily, value.textRed, value.textGreen, value.textBlue,
            value.letterSpacing, value.lineHeightPoints];
}
- (void)touchMultilineLayoutCacheKey:(NSString *)key {
    [self.multilineLayoutCacheOrder removeObject:key];
    [self.multilineLayoutCacheOrder addObject:key];
}
- (CJGuiInternalComposableMultilineLayoutCacheEntry *)cachedMultilineLayoutForNode:(CJGuiInternalComposableSceneNode *)node
                                                                               value:(NSString *)value
                                                                          attributes:(NSDictionary *)attributes
                                                                        contentWidth:(CGFloat)contentWidth {
    NSString *key = [self multilineLayoutCacheKeyForNode:node value:value contentWidth:contentWidth];
    CJGuiInternalComposableMultilineLayoutCacheEntry *entry = self.multilineLayoutCache[key];
    if (entry && fabs(entry.contentWidth - contentWidth) < 0.01) {
        if (![entry.value isEqualToString:value]) {
            // The node is inactive, so it has no native text-service state
            // to reconcile. Preserve its TextKit object graph and invalidate
            // only its storage content; visible glyphs are realized lazily by
            // draw, while an explicit focus/scroll query establishes an exact
            // document extent through the active path.
            [entry.storage beginEditing];
            [entry.storage replaceCharactersInRange:NSMakeRange(0, entry.storage.length) withString:value];
            if (value.length > 0) [entry.storage setAttributes:attributes range:NSMakeRange(0, value.length)];
            [entry.storage endEditing];
            entry.value = value;
        }
        [self touchMultilineLayoutCacheKey:key];
        return entry;
    }
    if (entry) {
        [self.multilineLayoutCache removeObjectForKey:key];
        [self.multilineLayoutCacheOrder removeObject:key];
    }
    while (self.multilineLayoutCacheOrder.count >= 16) {
        NSString *oldest = self.multilineLayoutCacheOrder.firstObject;
        [self.multilineLayoutCacheOrder removeObjectAtIndex:0];
        [self.multilineLayoutCache removeObjectForKey:oldest];
    }
    entry = [[CJGuiInternalComposableMultilineLayoutCacheEntry alloc] init];
    entry.value = value;
    entry.contentWidth = contentWidth;
    entry.storage = [[NSTextStorage alloc] initWithString:value attributes:attributes];
    entry.layoutManager = [[NSLayoutManager alloc] init];
    entry.layoutManager.allowsNonContiguousLayout = YES;
    entry.container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(contentWidth, CGFLOAT_MAX)];
    entry.container.lineFragmentPadding = 0.0;
    [entry.layoutManager addTextContainer:entry.container];
    [entry.storage addLayoutManager:entry.layoutManager];
    [entry.layoutManager ensureLayoutForTextContainer:entry.container];
    entry.maximumScroll = MAX(0.0, [entry.layoutManager usedRectForTextContainer:entry.container].size.height);
    self.multilineLayoutBuildCount += 1;
    self.multilineLayoutFullLayoutCount += 1;
    self.multilineLayoutCache[key] = entry;
    [self touchMultilineLayoutCacheKey:key];
    self.multilineLayoutCacheHighWater = (uint32_t)MIN(MAX((NSUInteger)self.multilineLayoutCacheHighWater,
                                                            self.multilineLayoutCache.count), UINT32_MAX);
    return entry;
}
// Computes the single contiguous UTF-16 replacement span turning `baseline`
// into `replacement`, with both spans expanded to composed-sequence (grapheme)
// boundaries in their own string. Returns NO when the edit replaces the whole
// body (nothing to preserve) — the caller then keeps the full-replace path.
static BOOL CjguiExternalReplacementRange(NSString *baseline, NSString *replacement,
                                          NSRange *outRemoved, NSRange *outInserted) {
    NSUInteger oldLen = baseline.length, newLen = replacement.length;
    if (oldLen == 0 || newLen == 0) return NO;
    NSUInteger prefix = 0;
    NSUInteger maxPrefix = MIN(oldLen, newLen);
    while (prefix < maxPrefix &&
           [baseline characterAtIndex:prefix] == [replacement characterAtIndex:prefix]) prefix += 1;
    NSUInteger suffix = 0;
    NSUInteger maxSuffix = maxPrefix - prefix;
    while (suffix < maxSuffix &&
           [baseline characterAtIndex:oldLen - 1 - suffix] == [replacement characterAtIndex:newLen - 1 - suffix]) {
        suffix += 1;
    }
    NSUInteger removedStart = prefix, removedEnd = oldLen - suffix;
    // Expand the removed span to composed-sequence boundaries in the baseline:
    // a change inside one emoji/ZWJ cluster invalidates the whole cluster.
    if (removedStart < removedEnd && removedStart > 0) {
        removedStart = [baseline rangeOfComposedCharacterSequenceAtIndex:removedStart].location;
    }
    if (removedEnd > removedStart && removedEnd < oldLen) {
        removedEnd = NSMaxRange([baseline rangeOfComposedCharacterSequenceAtIndex:removedEnd - 1]);
    }
    // The prefix and suffix spans are identical in both strings, so the
    // expanded boundaries map 1:1 onto the replacement.
    NSUInteger insertedEnd = newLen - (oldLen - removedEnd);
    // Pure insertions (removed span empty) and pure deletions (inserted span
    // empty) are legitimate local edits; only a change of the WHOLE body has
    // nothing to preserve.
    if (removedEnd < removedStart || insertedEnd < removedStart) return NO;
    // A span touching more than half the old body gains nothing from a local
    // replace; the full-replace path stays the legal fallback.
    if (removedEnd - removedStart > oldLen / 2) return NO;
    if (outRemoved) *outRemoved = NSMakeRange(removedStart, removedEnd - removedStart);
    if (outInserted) *outInserted = NSMakeRange(removedStart, insertedEnd - removedStart);
    return YES;
}
// Map an old UTF-16 endpoint into the replacement. A pure insertion retains
// the existing before-insertion affinity at its boundary; a removed endpoint
// lands at the new tail, while the old tail and later positions shift by the
// edit delta. The caller clamps and snaps the resulting selection to clusters.
static NSUInteger CjguiMapCharacterAfterReplacement(NSUInteger position, NSRange removed,
                                                      NSUInteger insertedLength) {
    NSUInteger oldEnd = NSMaxRange(removed);
    NSUInteger newEnd = removed.location + insertedLength;
    if (position < removed.location || (removed.length == 0 && position == removed.location)) return position;
    if (position < oldEnd) return newEnd;
    if (insertedLength >= removed.length) return position + insertedLength - removed.length;
    return position - MIN(position, removed.length - insertedLength);
}
static BOOL CjguiPlainAsciiEditSpan(NSString *value, NSRange range) {
    if (!value || NSMaxRange(range) > value.length) return NO;
    for (NSUInteger index = range.location; index < NSMaxRange(range); index++) {
        unichar character = [value characterAtIndex:index];
        if (character < 0x20 || character > 0x7e) return NO;
    }
    return YES;
}
static BOOL CjguiPlainAsciiParagraph(NSString *value, NSRange range) {
    if (!value || NSMaxRange(range) > value.length || range.length == 0) return NO;
    NSRange content = range;
    if ([value characterAtIndex:NSMaxRange(range) - 1] == '\n') content.length -= 1;
    return CjguiPlainAsciiEditSpan(value, content);
}
// Defined with the reanchor entry points below; the projection accept path is
// the only other caller (it installs an armed request under the same readback).
static CjguiInternalRendererStatus
CjguiInstallCompositionReanchor(CJGuiInternalComposableSceneOverlay *overlay,
                                CJGuiInternalComposableInputProxy *proxy, NSString *base,
                                uint32_t replacementStart16, uint32_t replacementLength16,
                                uint32_t *outMechanism, NSRange *outMarked, NSRange *outInner);

- (void)recordActiveLocalEdit {
    self.activeLocalEditGeneration = self.activeLocalEditGeneration == UINT64_MAX
        ? 1 : self.activeLocalEditGeneration + 1;
    self.activeLocalEditSettledGeneration = 0;
    self.activeLocalEditAwaitingOwner = YES;
    self.activeLocalEditProjectionVersion = self.activeProjectionVersion;
    self.activeLocalEditProxy = self.inputProxy;
    self.activeLocalEditBindingEpoch = self.session.ownedTextSessionBindingEpoch;
    self.activeLocalEditNodeId = self.activeNodeId;
    self.activeLocalEditResourceId = self.activeNodeResourceId;
    self.activeLocalEditNodeKind = self.activeNodeKind;
}
- (BOOL)activeLocalEditNeedsOwnerSettlement {
    return self.activeLocalEditAwaitingOwner &&
        (!self.activeLocalEditGeneration ||
         self.activeLocalEditSettledGeneration != self.activeLocalEditGeneration ||
         self.activeLocalEditProxy != self.inputProxy ||
         self.activeLocalEditBindingEpoch != self.session.ownedTextSessionBindingEpoch);
}
- (void)settleActiveLocalEditForAcceptedNode:(CJGuiInternalComposableSceneNode *)node {
    if (!self.activeLocalEditAwaitingOwner || !self.activeLocalEditGeneration ||
        self.activeLocalEditProxy != self.inputProxy ||
        self.activeLocalEditBindingEpoch != self.session.ownedTextSessionBindingEpoch ||
        node.node.nodeId != self.activeLocalEditNodeId ||
        node.node.resourceId != self.activeLocalEditResourceId ||
        node.node.nodeKind != self.activeLocalEditNodeKind ||
        node.node.projectionVersion <= self.activeLocalEditProjectionVersion ||
        node.node.projectionVersion != self.session.composableSceneVersion ||
        self.inputProxy.hasMarkedText || self.compositionTerminalInFlight ||
        self.activeTextRangeEditPending || self.activeTextFallbackHasPendingEdit ||
        ![self.inputProxy.string isEqualToString:node.value ?: @""]) return;
    for (CJGuiInternalQueuedInteraction *input in self.session.pendingInteractions) {
        if (input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
            (input.nodeId == node.node.nodeId && input.resourceId == node.node.resourceId &&
             (input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION))) return;
    }
    if (self.activeLocalEditSettledGeneration == self.activeLocalEditGeneration) return;
    self.activeLocalEditSettledGeneration = self.activeLocalEditGeneration;
    if (CjguiOwnerFormattedProjectionEnabled()) fprintf(stderr,
        "CJGUI_SOURCE_LOCAL_EDIT_SETTLED session=%llu binding=%llu node=%llu resource=%lld captured_scene=%llu accepted_scene=%llu generation=%llu proxy=%p bytes=%lu\n",
        (unsigned long long)self.session.rendererSessionToken, (unsigned long long)self.activeLocalEditBindingEpoch,
        (unsigned long long)node.node.nodeId, (long long)node.node.resourceId,
        (unsigned long long)self.activeLocalEditProjectionVersion, (unsigned long long)node.node.projectionVersion,
        (unsigned long long)self.activeLocalEditGeneration, self.inputProxy,
        (unsigned long)[self.inputProxy.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}
