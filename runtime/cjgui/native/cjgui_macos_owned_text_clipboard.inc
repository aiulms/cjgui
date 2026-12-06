#import <CommonCrypto/CommonDigest.h>

// Small process-local clipboard representation for owners that hold their own text.
static NSPasteboardType const kCjguiOwnedTextClipboardType = @"org.cjgui.owned-text-clipboard-token";
static NSString *gCjguiOwnedTextClipboardBoardName;
static NSData *gCjguiOwnedTextClipboardToken;
static NSInteger gCjguiOwnedTextClipboardChangeCount;
static const NSUInteger kCjguiOwnedTextClipboardTokenBytes = 256;

static NSData *CjguiValidateOwnedTextClipboardToken(const uint8_t *bytes, uint32_t length) {
    if (!bytes || !length || length > kCjguiOwnedTextClipboardTokenBytes || memchr(bytes, 0, length)) return nil;
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding]
        ? [NSData dataWithBytes:bytes length:length] : nil;
}

static BOOL CjguiPublishOwnedTextClipboardOnMain(NSPasteboard *board, NSData *token, NSString *standardText) {
    if (!board || !token.length || token.length > kCjguiOwnedTextClipboardTokenBytes) return NO;
    NSPasteboardItem *item = [NSPasteboardItem new];
    if (![item setData:token forType:kCjguiOwnedTextClipboardType] ||
        (standardText && ![item setString:standardText forType:NSPasteboardTypeString])) return NO;
    NSInteger changeCount = [board clearContents];
    if (board.changeCount != changeCount || ![board writeObjects:@[item]] ||
        board.changeCount != changeCount) return NO;
    if (![[board dataForType:kCjguiOwnedTextClipboardType] isEqualToData:token] ||
        (standardText && ![[board stringForType:NSPasteboardTypeString] isEqualToString:standardText]) ||
        board.changeCount != changeCount) return NO;
    gCjguiOwnedTextClipboardBoardName = [board.name copy];
    gCjguiOwnedTextClipboardChangeCount = changeCount;
    gCjguiOwnedTextClipboardToken = [token copy];
    return YES;
}

static NSData *CjguiOwnedTextClipboardCurrentToken(NSPasteboard *board) {
    if (!gCjguiOwnedTextClipboardToken || ![board.name isEqual:gCjguiOwnedTextClipboardBoardName] ||
        board.changeCount != gCjguiOwnedTextClipboardChangeCount) return nil;
    NSData *actual = [board dataForType:kCjguiOwnedTextClipboardType];
    return board.changeCount == gCjguiOwnedTextClipboardChangeCount &&
        [actual isEqualToData:gCjguiOwnedTextClipboardToken] ? gCjguiOwnedTextClipboardToken : nil;
}

CjguiInternalRendererStatus cjgui_internal_renderer_enable_owned_text_clipboard(
    uint64_t session, uint64_t generation, uint64_t transfer) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!generation || !transfer || generation != ctx.sessionGeneration ||
            transfer != ctx.selectionReceiptTransferId || transfer != ctx.installedRangeBasis.selectionTransferId ||
            !CjguiInstalledRangeBasisMatchesActual(ctx, ctx.composableSceneOverlay))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.ownedTextClipboardEnabled = YES;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static CjguiInternalRendererStatus CjguiOnOwnedTextClipboard(
    CjguiInternalRendererStatus (^operation)(NSPasteboard *)) {
    if (CjguiIsMainThread()) return operation(NSPasteboard.generalPasteboard);
    if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    dispatch_sync(dispatch_get_main_queue(), ^{ status = operation(NSPasteboard.generalPasteboard); });
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_publish_owned_text_clipboard(
    const uint8_t *tokenBytes, uint32_t length, const uint8_t *plainBytes, uint32_t plainLength) {
    NSData *token = CjguiValidateOwnedTextClipboardToken(tokenBytes, length);
    if (!token || plainLength > 1024u * 1024u || (plainLength && !plainBytes))
        return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    NSString *plain = plainLength
        ? [[NSString alloc] initWithBytes:plainBytes length:plainLength encoding:NSUTF8StringEncoding] : nil;
    if (plainLength && !plain) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    return CjguiOnOwnedTextClipboard(^CjguiInternalRendererStatus(NSPasteboard *board) {
        if (!CjguiPublishOwnedTextClipboardOnMain(board, token, plain))
            return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
        if (getenv("CJGUI_TRACE_IME_PUMP")) {
            uint8_t digest[CC_SHA256_DIGEST_LENGTH];
            CC_SHA256(token.bytes, (CC_LONG)token.length, digest);
            static const char hexadecimal[] = "0123456789abcdef";
            char digestHex[2 * CC_SHA256_DIGEST_LENGTH + 1] = {0};
            for (NSUInteger i = 0; i < sizeof(digest); ++i) {
                digestHex[2 * i] = hexadecimal[digest[i] >> 4];
                digestHex[2 * i + 1] = hexadecimal[digest[i] & 15u];
            }
            fprintf(stderr, "CJGUI_OWNED_TEXT_CLIPBOARD phase=publish change=%lld private_bytes=%u standard_bytes=%u "
                "marker_sha256=%s\n", (long long)gCjguiOwnedTextClipboardChangeCount, length, plainLength, digestHex);
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owns_text_clipboard_token(
    const uint8_t *tokenBytes, uint32_t length) {
    NSData *token = CjguiValidateOwnedTextClipboardToken(tokenBytes, length);
    if (!token) return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    return CjguiOnOwnedTextClipboard(^CjguiInternalRendererStatus(NSPasteboard *board) {
        return [CjguiOwnedTextClipboardCurrentToken(board) isEqualToData:token]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    });
}

static BOOL CjguiRefuseOwnedTextClipboardPaste(CJGuiInternalSession *ctx, const char *reason) {
    if (getenv("CJGUI_TRACE_IME_PUMP"))
        fprintf(stderr, "CJGUI_OWNED_TEXT_CLIPBOARD phase=refused session=%llu reason=%s committed=false\n",
            (unsigned long long)ctx.rendererSessionToken, reason);
    return YES;
}

// A queued token owns no proxy mutation. The product checks the captured
// receipt again before taking a file lease or starting an owner operation.
static BOOL CjguiTryOwnedTextClipboardPaste(CJGuiInternalComposableSceneOverlay *overlay, NSPasteboard *board) {
    CJGuiInternalSession *ctx = overlay.session;
    if (!ctx.ownedTextClipboardEnabled || !ctx.window.isKeyWindow || ctx.composableSceneOverlay != overlay ||
        overlay.activeNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        overlay.activeNodeId != ctx.ownedTextSessionNodeId ||
        overlay.activeNodeResourceId != ctx.ownedTextSessionResourceId) return NO;
    NSData *token = CjguiOwnedTextClipboardCurrentToken(board);
    if (!token) return NO;
    // The registered visual text responder has recognized an owned token.
    // An unsettled selection must not fall through to the compatibility string.
    if (overlay.applyingProjection || ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
        ctx.pumpedInstalledRangeIntent || ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
        ctx.selectionTransferId || overlay.pointerCaptureActive ||
        (ctx.ownerSelectionHandoff.valid && !ctx.ownerSelectionHandoff.completed) ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay))
        return CjguiRefuseOwnedTextClipboardPaste(ctx, "actual_installation_pending");
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    CjguiInternalInstalledRangeCandidate a = basis.candidate;
    NSRange selection = overlay.inputProxy.selectedRange;
    if (!basis.hasReceipt || basis.proxyNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        ctx.ownedTextSourceNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        ctx.ownedTextSourceResourceId <= 0 || !a.windowInstanceToken || !a.contextEpoch ||
        !basis.selectionTransferId || !basis.installedProjectionVersion ||
        ctx.selectionReceiptTransferId != basis.selectionTransferId ||
        ctx.selectionReceiptSceneVersion != a.installedSceneVersion ||
        ctx.selectionReceiptBindingEpoch != a.bindingEpoch ||
        ctx.selectionReceiptProxyGeneration != basis.proxyGeneration ||
        ctx.selectionReceiptNativeRevision != overlay.installedRangeSelectionRevision ||
        ctx.selectionReceiptFocusNodeId != a.nodeId || ctx.selectionReceiptFocusResourceId != a.resourceId ||
        ctx.selectionReceiptFocusNodeKind != basis.proxyNodeKind ||
        ctx.selectionReceiptOwnerVersion < 0 || ctx.selectionReceiptOwnerRevision < 0 ||
        ctx.selectionReceiptOwnerVersion != ctx.installedRangeObservedAckVersion ||
        selection.location != basis.actualSelectionStart16 || NSMaxRange(selection) != basis.actualSelectionEnd16 ||
        ![basis.sourceUtf8 isEqualToData:[overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
            allowLossyConversion:NO]]) return CjguiRefuseOwnedTextClipboardPaste(ctx, "actual_installation_mismatch");
    if (ctx.nextOwnedTextClipboardEventId == UINT64_MAX)
        return CjguiRefuseOwnedTextClipboardPaste(ctx, "event_id_exhausted");
    CJGuiInternalTransferDeliveryIdentity *delivery = [ctx.transfers prepareDirectDelivery];
    if (!delivery) return CjguiRefuseOwnedTextClipboardPaste(ctx, "delivery_unavailable");
    CJGuiInternalQueuedInteraction *event = [[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_OWNED_TEXT_CLIPBOARD_PASTE
        recordIndex:0 selectionStart:(uint32_t)selection.location selectionEnd:(uint32_t)NSMaxRange(selection)
        formText:@"" nodeId:a.nodeId projectionVersion:a.installedSceneVersion
        resourceId:a.resourceId nodeKind:basis.proxyNodeKind];
    if (!event) return CjguiRefuseOwnedTextClipboardPaste(ctx, "event_unavailable");
    event.bindingEpoch = a.bindingEpoch;
    event.dataTransferEventId = ctx.nextOwnedTextClipboardEventId + 1;
    event.transferDeliveryIdentity = delivery;
    event.dataTransferBytes = token;
    event.dataTransferFormat = @"cjgui.owned-text-clipboard-token";
    event.dataTransferSourceKind = @"owned_text_clipboard";
    // Keep the projection from the actual installation receipt. A later scene
    // can publish new geometry while the same input proxy and selection remain installed.
    event.dataTransferSourceIdentity = [NSString stringWithFormat:@"%llu:%llu:%llu:%llu:%llu:%llu:%llu:%lld",
        (unsigned long long)ctx.sessionGeneration, (unsigned long long)a.windowInstanceToken,
        (unsigned long long)basis.selectionTransferId, (unsigned long long)basis.proxyGeneration,
        (unsigned long long)overlay.installedRangeSelectionRevision,
        (unsigned long long)basis.installedProjectionVersion, (unsigned long long)a.contextEpoch,
        (long long)ctx.selectionReceiptOwnerRevision];
    event.dataTransferSourceId = ctx.ownedTextSourceResourceId;
    event.expectedOwnerVersion = ctx.selectionReceiptOwnerVersion;
    if ([ctx appendFrozenTransfer:event]) {
        ctx.nextOwnedTextClipboardEventId = event.dataTransferEventId;
        if (getenv("CJGUI_TRACE_IME_PUMP"))
            fprintf(stderr, "CJGUI_OWNED_TEXT_CLIPBOARD phase=enqueued session=%llu event=%llu transfer=%llu "
                "owner=%lld resource=%lld binding=%llu scene=%llu install_projection=%llu live_projection=%llu "
                "native_revision=%llu proxy_bytes=%lu\n",
                (unsigned long long)ctx.rendererSessionToken, (unsigned long long)event.dataTransferEventId,
                (unsigned long long)basis.selectionTransferId, (long long)event.expectedOwnerVersion,
                (long long)event.dataTransferSourceId, (unsigned long long)a.bindingEpoch,
                (unsigned long long)a.installedSceneVersion,
                (unsigned long long)basis.installedProjectionVersion, (unsigned long long)overlay.activeProjectionVersion,
                (unsigned long long)overlay.installedRangeSelectionRevision, (unsigned long)basis.sourceUtf8.length);
    } else {
        ctx.pendingInputQueueFullNotice = YES;
    }
    [ctx noteTransferWork];
    return YES;
}
