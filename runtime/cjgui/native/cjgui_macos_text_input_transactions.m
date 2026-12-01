#import "cjgui_macos_text_input_transactions.h"

#include <string.h>

@interface CjguiDeferredTextDraft ()
@property(nonatomic, strong) NSTextView *editor;
@property(nonatomic, weak) CJGuiInternalComposableInputHost *host;
@property(nonatomic, strong) CjguiCaretInputSnapshot *origin;
@property(nonatomic, strong) CjguiCaretInputSnapshot *successor;
@property(nonatomic, assign) uint64_t identity;
@property(nonatomic, assign) uint64_t handoffIdentity;
@property(nonatomic, assign) int64_t ownerSelectionRevision;
@property(nonatomic, assign) int64_t anchorByte;
@property(nonatomic, assign) int64_t focusByte;
@property(nonatomic, assign) BOOL detached;
@property(nonatomic, assign) BOOL full;
@end

@implementation CjguiDeferredTextDraft
- (void)bindAuthorizedHandoff:(uint64_t)handoff origin:(CjguiCaretInputSnapshot *)origin
    anchor:(int64_t)anchor focus:(int64_t)focus {
    self.origin = origin;
    self.handoffIdentity = handoff;
    self.anchorByte = anchor;
    self.focusByte = focus;
}

- (void)recordAuthorizedSuccessor:(CjguiCaretInputSnapshot *)successor {
    self.successor = successor;
}
@end

@implementation CjguiSourceProxyPreparation
@end

@implementation CjguiTextInputTransactions {
    uint64_t _openingDraftSerial;
    NSMutableArray<CjguiSourceProxyPreparation *> *_retiringPreparations;
}

- (BOOL)canOpenDraft {
    return !_openingDraft && _openingDraftSerial != UINT64_MAX;
}

- (CjguiDeferredTextDraft *)openAuthorizedDraftForHost:(CJGuiInternalComposableInputHost *)host
    origin:(CjguiCaretInputSnapshot *)origin ownerSelectionRevision:(int64_t)revision {
    CjguiDeferredTextDraft *draft = [CjguiDeferredTextDraft new];
    draft.editor = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 400, 80)];
    draft.editor.richText = NO;
    draft.editor.allowsUndo = NO;
    draft.identity = ++_openingDraftSerial;
    draft.host = host;
    draft.origin = origin;
    draft.ownerSelectionRevision = revision;
    _openingDraft = draft;
    return draft;
}

- (BOOL)detachOpeningDraft {
    if (!_openingDraft || _openingDraft.detached) return NO;
    _openingDraft.detached = YES;
    return YES;
}

- (void)releaseOpeningDraft:(CjguiDeferredTextDraft *)draft {
    if (_openingDraft == draft) _openingDraft = nil;
}

- (NSArray<CjguiSourceProxyPreparation *> *)retiringSourceProxyPreparations {
    return _retiringPreparations;
}

- (BOOL)canPrepareSourceProxy {
    return _retiringPreparations.count < 2;
}

- (void)rememberSourceProxyPreparation:(CjguiSourceProxyPreparation *)preparation {
    _sourceProxyPreparation = preparation;
}

- (void)retireSourceProxyPreparation:(CjguiSourceProxyPreparation *)preparation {
    _sourceProxyPreparation = nil;
    if (!_retiringPreparations) _retiringPreparations = [NSMutableArray array];
    [_retiringPreparations addObject:preparation];
}

- (void)releaseNextRetiredSourceProxyResource {
    CjguiSourceProxyPreparation *preparation = _retiringPreparations.firstObject;
    if (!preparation) return;
    if (preparation.textures.count) { [preparation.textures removeLastObject]; return; }
    if (preparation.target) { preparation.target = nil; return; }
    if (preparation.painter) { preparation.painter = nil; return; }
    if (preparation.sourceLayout) { preparation.sourceLayout = nil; return; }
    if (preparation.overlay) { preparation.overlay = nil; return; }
    [_retiringPreparations removeObjectAtIndex:0];
}

- (void)releaseAllSourceProxyPreparations {
    _sourceProxyPreparation = nil;
    [_retiringPreparations removeAllObjects];
}

@end

static const NSUInteger kCjguiDeferredTextBytes = 8192;

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDeferredDraftAccepts(CjguiDeferredTextDraft *draft, id value, NSRange range) {
    NSTextView *editor = draft.editor;
    NSString *text = [value isKindOfClass:[NSAttributedString class]] ? [value string] : value;
    if (![text isKindOfClass:[NSString class]]) return NO;
    if (range.location == NSNotFound) range = editor.hasMarkedText ? editor.markedRange : editor.selectedRange;
    NSString *old = editor.string ?: @"";
    if (range.location > old.length || range.length > old.length - range.location) return NO;
    NSUInteger prior = [old lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSUInteger replaced = [[old substringWithRange:range] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSUInteger inserted = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    draft.full = inserted > kCjguiDeferredTextBytes - (prior - replaced);
    return !draft.full;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiCopyDeferredDraftState(
    CjguiDeferredTextDraft *draft, uint64_t *metadata, uint8_t *text, uint32_t capacity) {
    if (!metadata) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSData *bytes = [draft.editor.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!bytes || bytes.length > capacity || (bytes.length && !text))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    metadata[0] = draft.identity;
    metadata[1] = (draft.detached ? 1u : 0u) | (draft.editor.hasMarkedText ? 2u : 0u) |
        (draft.full ? 4u : 0u);
    metadata[2] = bytes.length;
    if (bytes.length) memcpy(text, bytes.bytes, bytes.length);
    return CJGUI_INTERNAL_RENDERER_OK;
}
