#import "cjgui_macos_interaction_queue.h"

@implementation CJGuiInternalQueuedInteraction

- (instancetype)initWithKind:(uint32_t)kind recordIndex:(uint32_t)recordIndex
              selectionStart:(uint32_t)selectionStart selectionEnd:(uint32_t)selectionEnd
                    formText:(NSString *)formText nodeId:(uint64_t)nodeId
           projectionVersion:(uint64_t)projectionVersion resourceId:(int64_t)resourceId
                     nodeKind:(uint32_t)nodeKind {
    self = [super init];
    if (!self) return nil;
    self.kind = kind;
    self.recordIndex = recordIndex;
    self.selectionStart = selectionStart;
    self.selectionEnd = selectionEnd;
    self.nodeId = nodeId;
    self.projectionVersion = projectionVersion;
    self.resourceId = resourceId;
    self.nodeKind = nodeKind;
    self.pointerX = 0;
    self.pointerY = 0;
    self.coordinateSessionGeneration = 0;
    self.coordinateEpoch = 0;
    self.formText = [formText copy] ?: @"";
    self.dataTransferFormat = @"";
    self.dataTransferSourceKind = @"";
    self.dataTransferSourceIdentity = @"";
    self.dataTransferSourceId = -1;
    self.compositionPhase = 0;
    self.replacementStart16 = -1;
    self.replacementLength16 = 0;
    self.markedStart16 = -1;
    self.markedLength16 = 0;
    self.compositionId = 0;
    self.bindingEpoch = 0;
    self.expectedOwnerVersion = -1;
    return self;
}

@end

@implementation CjguiInteractionQueue {
    NSMutableArray<CJGuiInternalQueuedInteraction *> *_entries;
}

- (instancetype)init {
    self = [super init];
    if (self) _entries = [NSMutableArray array];
    return self;
}

- (NSUInteger)count { return _entries.count; }
- (CJGuiInternalQueuedInteraction *)firstObject { return _entries.firstObject; }
- (CJGuiInternalQueuedInteraction *)lastObject { return _entries.lastObject; }
- (NSEnumerator<CJGuiInternalQueuedInteraction *> *)reverseObjectEnumerator { return _entries.reverseObjectEnumerator; }
- (id)copyWithZone:(NSZone *)zone { return [_entries copyWithZone:zone]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
    objects:(id __unsafe_unretained [])entries count:(NSUInteger)size {
    return [_entries countByEnumeratingWithState:state objects:entries count:size];
}
- (CJGuiInternalQueuedInteraction *)objectAtIndexedSubscript:(NSUInteger)index { return _entries[index]; }
- (NSUInteger)indexOfObjectIdenticalTo:(CJGuiInternalQueuedInteraction *)interaction {
    return [_entries indexOfObjectIdenticalTo:interaction];
}
- (void)addObject:(CJGuiInternalQueuedInteraction *)interaction { [_entries addObject:interaction]; }
- (void)insertObject:(CJGuiInternalQueuedInteraction *)interaction atIndex:(NSUInteger)index {
    [_entries insertObject:interaction atIndex:index];
}
- (void)removeObjectAtIndex:(NSUInteger)index { [_entries removeObjectAtIndex:index]; }
- (void)removeLastObject { [_entries removeLastObject]; }
- (void)removeObject:(CJGuiInternalQueuedInteraction *)interaction { [_entries removeObject:interaction]; }
- (void)removeObjectIdenticalTo:(CJGuiInternalQueuedInteraction *)interaction { [_entries removeObjectIdenticalTo:interaction]; }
- (void)removeAllObjects { [_entries removeAllObjects]; }
#ifdef CJGUI_INTERNAL_TESTING
- (void)exchangeObjectAtIndex:(NSUInteger)first withObjectAtIndex:(NSUInteger)second {
    [_entries exchangeObjectAtIndex:first withObjectAtIndex:second];
}
#endif

- (NSUInteger)occupancyIncludingReservedSlots:(NSUInteger)reservedSlots {
    return _entries.count + reservedSlots;
}

// Coalesce only consecutive notifications for the same form field. A later
// apply, focus or button event must still see all accepted input before it.
- (BOOL)enqueueFormKind:(uint32_t)kind recordIndex:(uint32_t)recordIndex text:(NSString *)text
         selectionStart:(uint32_t)selectionStart selectionEnd:(uint32_t)selectionEnd
          reservedSlots:(NSUInteger)reservedSlots {
    CJGuiInternalQueuedInteraction *last = _entries.lastObject;
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_TEXT_CHANGED &&
        last && last.kind == kind && last.recordIndex == recordIndex) {
        last.selectionStart = selectionStart;
        last.selectionEnd = selectionEnd;
        last.formText = [text copy] ?: @"";
        return YES;
    }
    if ([self occupancyIncludingReservedSlots:reservedSlots] >= kCjguiPendingInteractionCapacity) {
        self.fullNoticePending = YES;
        return NO;
    }
    CJGuiInternalQueuedInteraction *interaction = [[CJGuiInternalQueuedInteraction alloc] initWithKind:kind
        recordIndex:recordIndex selectionStart:selectionStart selectionEnd:selectionEnd
        formText:text nodeId:0 projectionVersion:0 resourceId:-1 nodeKind:0];
    if (!interaction) {
        self.fullNoticePending = YES;
        return NO;
    }
    // Form input carries no pointer-gesture modifiers.
    interaction.modifierFlags = 0;
    [_entries addObject:interaction];
    return YES;
}

- (CJGuiInternalQueuedInteraction *)coalesceTextKind:(uint32_t)kind recordIndex:(uint32_t)recordIndex
    identity:(CjguiInteractionIdentity)identity invocation:(id)invocation text:(NSString *)text selection:(NSRange)selection {
    if (kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED &&
        kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED) return nil;
    CJGuiInternalQueuedInteraction *last = _entries.lastObject;
    if (!last || last.kind != kind || last.recordIndex != recordIndex || last.nodeId != identity.nodeId ||
        last.projectionVersion != identity.projectionVersion || last.resourceId != identity.resourceId ||
        last.nodeKind != identity.nodeKind || last.inputProductionInvocation != invocation) return nil;
    last.selectionStart = (uint32_t)MIN(selection.location, UINT32_MAX);
    last.selectionEnd = (uint32_t)MIN(NSMaxRange(selection), UINT32_MAX);
    last.formText = [text copy] ?: @"";
    // A fresh non-pointer notification must not inherit authority from a
    // previous gesture. The actual pointer callback stamps its own provenance.
    last.textNotificationPair = 0;
    last.hasPrecisePointer = NO;
    last.pointerX = 0; last.pointerY = 0;
    last.precisePointerX = 0; last.precisePointerY = 0;
    last.pointerTranslateX = 0; last.pointerTranslateY = 0;
    last.modifierFlags = 0;
    return last;
}

- (NSArray<CJGuiInternalQueuedInteraction *> *)promoteProducedForInvocation:(id)invocation {
    NSMutableArray<CJGuiInternalQueuedInteraction *> *produced = [NSMutableArray array];
    for (CJGuiInternalQueuedInteraction *interaction in _entries)
        if (invocation && interaction.inputProductionInvocation == invocation) [produced addObject:interaction];
    [_entries removeObjectsInArray:produced];
    if (produced.count) [_entries insertObjects:produced
        atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, produced.count)]];
    return produced;
}

@end
