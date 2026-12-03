- (BOOL)activateInputHost {
    if (self.detachedSourcePreparation || !self.window || self.inputHost.window != self.window) return NO;
    if (CjguiInputProxyIsFirstResponder(self)) return YES;
    return [self.window makeFirstResponder:self.inputHost] && CjguiInputProxyIsFirstResponder(self);
}
// Both graphs remain strongly held. No AppKit setter, allocation, notification,
// delegate callback or resource destruction is allowed in this publication.
- (void)swapPrivateInputGraphWith:(CJGuiInternalComposableSceneOverlay *)other {
    __typeof__(_activeNodeIndex) old_activeNodeIndex = _activeNodeIndex; _activeNodeIndex = other->_activeNodeIndex; other->_activeNodeIndex = old_activeNodeIndex;
    __typeof__(_activeNodeId) old_activeNodeId = _activeNodeId; _activeNodeId = other->_activeNodeId; other->_activeNodeId = old_activeNodeId;
    __typeof__(_activeProjectionVersion) old_activeProjectionVersion = _activeProjectionVersion; _activeProjectionVersion = other->_activeProjectionVersion; other->_activeProjectionVersion = old_activeProjectionVersion;
    __typeof__(_activeNodeResourceId) old_activeNodeResourceId = _activeNodeResourceId; _activeNodeResourceId = other->_activeNodeResourceId; other->_activeNodeResourceId = old_activeNodeResourceId;
    __typeof__(_activeNodeKind) old_activeNodeKind = _activeNodeKind; _activeNodeKind = other->_activeNodeKind; other->_activeNodeKind = old_activeNodeKind;
    __typeof__(_multilineScrollOffset) old_multilineScrollOffset = _multilineScrollOffset; _multilineScrollOffset = other->_multilineScrollOffset; other->_multilineScrollOffset = old_multilineScrollOffset;
    __typeof__(_activeTextLayoutSignature) old_activeTextLayoutSignature = _activeTextLayoutSignature; _activeTextLayoutSignature = other->_activeTextLayoutSignature; other->_activeTextLayoutSignature = old_activeTextLayoutSignature;
    __typeof__(_activeTextAttributeSignature) old_activeTextAttributeSignature = _activeTextAttributeSignature; _activeTextAttributeSignature = other->_activeTextAttributeSignature; other->_activeTextAttributeSignature = old_activeTextAttributeSignature;
    __typeof__(_activeTextBaseFont) old_activeTextBaseFont = _activeTextBaseFont; _activeTextBaseFont = other->_activeTextBaseFont; other->_activeTextBaseFont = old_activeTextBaseFont;
    __typeof__(_inputProxyAssignedBaseFont) old_inputProxyAssignedBaseFont = _inputProxyAssignedBaseFont; _inputProxyAssignedBaseFont = other->_inputProxyAssignedBaseFont; other->_inputProxyAssignedBaseFont = old_inputProxyAssignedBaseFont;
    __typeof__(_activeTextFallbackRunsDirty) old_activeTextFallbackRunsDirty = _activeTextFallbackRunsDirty; _activeTextFallbackRunsDirty = other->_activeTextFallbackRunsDirty; other->_activeTextFallbackRunsDirty = old_activeTextFallbackRunsDirty;
    __typeof__(_activeTextFallbackNeedsFullRefresh) old_activeTextFallbackNeedsFullRefresh = _activeTextFallbackNeedsFullRefresh; _activeTextFallbackNeedsFullRefresh = other->_activeTextFallbackNeedsFullRefresh; other->_activeTextFallbackNeedsFullRefresh = old_activeTextFallbackNeedsFullRefresh;
    __typeof__(_activeTextFallbackHasDirtyRange) old_activeTextFallbackHasDirtyRange = _activeTextFallbackHasDirtyRange; _activeTextFallbackHasDirtyRange = other->_activeTextFallbackHasDirtyRange; other->_activeTextFallbackHasDirtyRange = old_activeTextFallbackHasDirtyRange;
    __typeof__(_activeTextFallbackDirtyRange) old_activeTextFallbackDirtyRange = _activeTextFallbackDirtyRange; _activeTextFallbackDirtyRange = other->_activeTextFallbackDirtyRange; other->_activeTextFallbackDirtyRange = old_activeTextFallbackDirtyRange;
    __typeof__(_activeTextFallbackHasPendingEdit) old_activeTextFallbackHasPendingEdit = _activeTextFallbackHasPendingEdit; _activeTextFallbackHasPendingEdit = other->_activeTextFallbackHasPendingEdit; other->_activeTextFallbackHasPendingEdit = old_activeTextFallbackHasPendingEdit;
    __typeof__(_activeTextFallbackPendingEditRange) old_activeTextFallbackPendingEditRange = _activeTextFallbackPendingEditRange; _activeTextFallbackPendingEditRange = other->_activeTextFallbackPendingEditRange; other->_activeTextFallbackPendingEditRange = old_activeTextFallbackPendingEditRange;
    __typeof__(_activeTextLayoutNeedsVisibleGlyphs) old_activeTextLayoutNeedsVisibleGlyphs = _activeTextLayoutNeedsVisibleGlyphs; _activeTextLayoutNeedsVisibleGlyphs = other->_activeTextLayoutNeedsVisibleGlyphs; other->_activeTextLayoutNeedsVisibleGlyphs = old_activeTextLayoutNeedsVisibleGlyphs;
    __typeof__(_activeTextHasExactContentHeight) old_activeTextHasExactContentHeight = _activeTextHasExactContentHeight; _activeTextHasExactContentHeight = other->_activeTextHasExactContentHeight; other->_activeTextHasExactContentHeight = old_activeTextHasExactContentHeight;
    __typeof__(_activeTextKnownContentHeight) old_activeTextKnownContentHeight = _activeTextKnownContentHeight; _activeTextKnownContentHeight = other->_activeTextKnownContentHeight; other->_activeTextKnownContentHeight = old_activeTextKnownContentHeight;
    __typeof__(_activeTextHasScrollAnchor) old_activeTextHasScrollAnchor = _activeTextHasScrollAnchor; _activeTextHasScrollAnchor = other->_activeTextHasScrollAnchor; other->_activeTextHasScrollAnchor = old_activeTextHasScrollAnchor;
    __typeof__(_activeTextScrollAnchorCharacter) old_activeTextScrollAnchorCharacter = _activeTextScrollAnchorCharacter; _activeTextScrollAnchorCharacter = other->_activeTextScrollAnchorCharacter; other->_activeTextScrollAnchorCharacter = old_activeTextScrollAnchorCharacter;
    __typeof__(_activeTextScrollAnchorViewportOffset) old_activeTextScrollAnchorViewportOffset = _activeTextScrollAnchorViewportOffset; _activeTextScrollAnchorViewportOffset = other->_activeTextScrollAnchorViewportOffset; other->_activeTextScrollAnchorViewportOffset = old_activeTextScrollAnchorViewportOffset;
    __typeof__(_activeTextBodyGeneration) old_activeTextBodyGeneration = _activeTextBodyGeneration; _activeTextBodyGeneration = other->_activeTextBodyGeneration; other->_activeTextBodyGeneration = old_activeTextBodyGeneration;
    __typeof__(_activeTextAttributedGeneration) old_activeTextAttributedGeneration = _activeTextAttributedGeneration; _activeTextAttributedGeneration = other->_activeTextAttributedGeneration; other->_activeTextAttributedGeneration = old_activeTextAttributedGeneration;
    __typeof__(_activeTextRunsSignature) old_activeTextRunsSignature = _activeTextRunsSignature; _activeTextRunsSignature = other->_activeTextRunsSignature; other->_activeTextRunsSignature = old_activeTextRunsSignature;
    __typeof__(_activeTextVisibleParagraphEnd) old_activeTextVisibleParagraphEnd = _activeTextVisibleParagraphEnd; _activeTextVisibleParagraphEnd = other->_activeTextVisibleParagraphEnd; other->_activeTextVisibleParagraphEnd = old_activeTextVisibleParagraphEnd;
    __typeof__(_activeTextDirtyVisibleRectValid) old_activeTextDirtyVisibleRectValid = _activeTextDirtyVisibleRectValid; _activeTextDirtyVisibleRectValid = other->_activeTextDirtyVisibleRectValid; other->_activeTextDirtyVisibleRectValid = old_activeTextDirtyVisibleRectValid;
    __typeof__(_activeTextDirtyVisibleRect) old_activeTextDirtyVisibleRect = _activeTextDirtyVisibleRect; _activeTextDirtyVisibleRect = other->_activeTextDirtyVisibleRect; other->_activeTextDirtyVisibleRect = old_activeTextDirtyVisibleRect;
    __typeof__(_activeTextRangeLayoutCount) old_activeTextRangeLayoutCount = _activeTextRangeLayoutCount; _activeTextRangeLayoutCount = other->_activeTextRangeLayoutCount; other->_activeTextRangeLayoutCount = old_activeTextRangeLayoutCount;
    __typeof__(_activeTextFullLayoutCount) old_activeTextFullLayoutCount = _activeTextFullLayoutCount; _activeTextFullLayoutCount = other->_activeTextFullLayoutCount; other->_activeTextFullLayoutCount = old_activeTextFullLayoutCount;
    __typeof__(_activeTextTextureRetryKey) old_activeTextTextureRetryKey = _activeTextTextureRetryKey; _activeTextTextureRetryKey = other->_activeTextTextureRetryKey; other->_activeTextTextureRetryKey = old_activeTextTextureRetryKey;
    __typeof__(_activeTextTextureRetryCount) old_activeTextTextureRetryCount = _activeTextTextureRetryCount; _activeTextTextureRetryCount = other->_activeTextTextureRetryCount; other->_activeTextTextureRetryCount = old_activeTextTextureRetryCount;
    __typeof__(_activeTextTexturePreparationFailed) old_activeTextTexturePreparationFailed = _activeTextTexturePreparationFailed; _activeTextTexturePreparationFailed = other->_activeTextTexturePreparationFailed; other->_activeTextTexturePreparationFailed = old_activeTextTexturePreparationFailed;
    __typeof__(_sourceInputParked) old_sourceInputParked = _sourceInputParked; _sourceInputParked = other->_sourceInputParked; other->_sourceInputParked = old_sourceInputParked;
    __typeof__(_activeLocalEditAwaitingOwner) old_activeLocalEditAwaitingOwner = _activeLocalEditAwaitingOwner; _activeLocalEditAwaitingOwner = other->_activeLocalEditAwaitingOwner; other->_activeLocalEditAwaitingOwner = old_activeLocalEditAwaitingOwner;
    __typeof__(_activeLocalEditProjectionVersion) old_activeLocalEditProjectionVersion = _activeLocalEditProjectionVersion; _activeLocalEditProjectionVersion = other->_activeLocalEditProjectionVersion; other->_activeLocalEditProjectionVersion = old_activeLocalEditProjectionVersion;
    __typeof__(_activeLocalEditGeneration) old_activeLocalEditGeneration = _activeLocalEditGeneration; _activeLocalEditGeneration = other->_activeLocalEditGeneration; other->_activeLocalEditGeneration = old_activeLocalEditGeneration;
    __typeof__(_activeLocalEditSettledGeneration) old_activeLocalEditSettledGeneration = _activeLocalEditSettledGeneration; _activeLocalEditSettledGeneration = other->_activeLocalEditSettledGeneration; other->_activeLocalEditSettledGeneration = old_activeLocalEditSettledGeneration;
    __typeof__(_activeLocalEditProxy) old_activeLocalEditProxy = _activeLocalEditProxy; _activeLocalEditProxy = other->_activeLocalEditProxy; other->_activeLocalEditProxy = old_activeLocalEditProxy;
    __typeof__(_activeLocalEditBindingEpoch) old_activeLocalEditBindingEpoch = _activeLocalEditBindingEpoch; _activeLocalEditBindingEpoch = other->_activeLocalEditBindingEpoch; other->_activeLocalEditBindingEpoch = old_activeLocalEditBindingEpoch;
    __typeof__(_activeLocalEditNodeId) old_activeLocalEditNodeId = _activeLocalEditNodeId; _activeLocalEditNodeId = other->_activeLocalEditNodeId; other->_activeLocalEditNodeId = old_activeLocalEditNodeId;
    __typeof__(_activeLocalEditResourceId) old_activeLocalEditResourceId = _activeLocalEditResourceId; _activeLocalEditResourceId = other->_activeLocalEditResourceId; other->_activeLocalEditResourceId = old_activeLocalEditResourceId;
    __typeof__(_activeLocalEditNodeKind) old_activeLocalEditNodeKind = _activeLocalEditNodeKind; _activeLocalEditNodeKind = other->_activeLocalEditNodeKind; other->_activeLocalEditNodeKind = old_activeLocalEditNodeKind;
    __typeof__(_inputProxy) old_inputProxy = _inputProxy; _inputProxy = other->_inputProxy; other->_inputProxy = old_inputProxy;
    __typeof__(_inputScrollProxy) old_inputScrollProxy = _inputScrollProxy; _inputScrollProxy = other->_inputScrollProxy; other->_inputScrollProxy = old_inputScrollProxy;
    __typeof__(_multilineScrollOffsets) old_multilineScrollOffsets = _multilineScrollOffsets; _multilineScrollOffsets = other->_multilineScrollOffsets; other->_multilineScrollOffsets = old_multilineScrollOffsets;
    __typeof__(_multilineLayoutCache) old_multilineLayoutCache = _multilineLayoutCache; _multilineLayoutCache = other->_multilineLayoutCache; other->_multilineLayoutCache = old_multilineLayoutCache;
    __typeof__(_multilineLayoutCacheOrder) old_multilineLayoutCacheOrder = _multilineLayoutCacheOrder; _multilineLayoutCacheOrder = other->_multilineLayoutCacheOrder; other->_multilineLayoutCacheOrder = old_multilineLayoutCacheOrder;
}

- (void)setFrameOrigin:(NSPoint)newOrigin {
    BOOL changed=!NSEqualPoints(self.frame.origin,newOrigin);
    [super setFrameOrigin:newOrigin];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrameSize:(NSSize)newSize {
    BOOL changed=!NSEqualSizes(self.frame.size,newSize);
    [super setFrameSize:newSize];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBoundsOrigin:(NSPoint)newOrigin {
    BOOL changed=!NSEqualPoints(self.bounds.origin,newOrigin);
    [super setBoundsOrigin:newOrigin];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBoundsSize:(NSSize)newSize {
    BOOL changed=!NSEqualSizes(self.bounds.size,newSize);
    [super setBoundsSize:newSize];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrame:(NSRect)newFrame {
    BOOL changed=!NSEqualRects(self.frame,newFrame);
    [super setFrame:newFrame];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBounds:(NSRect)newBounds {
    BOOL changed=!NSEqualRects(self.bounds,newBounds);
    [super setBounds:newBounds];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrameRotation:(CGFloat)rotation {
    BOOL changed=self.frameRotation!=rotation;
    [super setFrameRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrameCenterRotation:(CGFloat)rotation {
    BOOL changed=self.frameCenterRotation!=rotation;
    [super setFrameCenterRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBoundsRotation:(CGFloat)rotation {
    BOOL changed=self.boundsRotation!=rotation;
    [super setBoundsRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)viewDidMoveToWindow {
    NSWindow *priorWindow=self.window;
    [super viewDidMoveToWindow];
    if(priorWindow!=self.window) CjguiBumpCoordinateLifetimeForSession(self.session);
    if (@available(macOS 14.0, *)) {
        if (!self.window) {
            [self.acceptedPaintDisplayLink invalidate];
            self.acceptedPaintDisplayLink = nil;
        }
    }
    if (self.window && self.acceptedScenePresentScheduled) [self armAcceptedScenePresent];
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    CjguiBumpCoordinateLifetimeForSession(self.session);
}

#include "cjgui_macos_caret_blink.inc"

- (void)dealloc {
    self.caretBlinkGeneration += 1;
    if (@available(macOS 14.0, *)) [self.acceptedPaintDisplayLink invalidate];
    if (self.dataTransferDragSessionActive) {
        self.dataTransferDragSessionActive = NO;
        if (gCjguiActiveDataTransferDragSessions > 0) gCjguiActiveDataTransferDragSessions -= 1;
    }
}
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session {
    return [self initWithFrame:frame session:session sourceLayout:nil targetNode:nil typingAttributes:nil];
}

- (instancetype)initForSelectionBPreparationWithFrame:(NSRect)frame
    session:(CJGuiInternalSession *)session sourceLayout:(CjguiPreparedTextNodeLayout *)source
    targetNode:(CJGuiInternalComposableSceneNode *)node typingAttributes:(NSDictionary *)typingAttributes {
    if (!source || !source.container || !source.layoutManager || !source.storage || !node ||
        source.layoutManager.textStorage != source.storage ||
        source.layoutManager.textContainers.count != 1 || source.layoutManager.textContainers.firstObject != source.container)
        return nil;
    return [self initWithFrame:frame session:session sourceLayout:source targetNode:node
        typingAttributes:typingAttributes];
}

- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session
    sourceLayout:(CjguiPreparedTextNodeLayout *)source targetNode:(CJGuiInternalComposableSceneNode *)node
    typingAttributes:(NSDictionary *)typingAttributes {
    self = [super initWithFrame:frame]; if (!self) return nil;
    self.session = session; self.nodes = @[];
    self.accessibilityProjection = [[CjguiMacAccessibilityProjection alloc] initWithHost:self];
    self.activeNodeIndex = NSNotFound; self.activeNodeId = 0; self.activeProjectionVersion = 0;
    self.activeNodeResourceId = -1; self.activeNodeKind = 0; self.wantsLayer = NO;
    if (source) {
        // Establish private preparation ownership before creating any AppKit
        // adapter. No host, window responder, or drag service belongs to B.
        self.detachedSourcePreparation = YES;
        self.applyingProjection = YES;
    }
    self.caretBlinkVisible = YES;
    self.caretBlinkSelection = NSMakeRange(NSNotFound, 0);
    self.multilineScrollOffset = 0.0;
    self.multilineScrollOffsets = [NSMutableDictionary dictionary];
    self.multilineLayoutCache = [NSMutableDictionary dictionary];
    self.multilineLayoutCacheOrder = [NSMutableArray array];
    self.multilineLayoutCacheHighWater = 0;
    self.activeTextLayoutSignature = nil;
    self.activeTextLayoutNeedsVisibleGlyphs = NO;
    self.activeTextHasExactContentHeight = NO;
    self.activeTextKnownContentHeight = 0.0;
    self.activeTextHasScrollAnchor = NO;
    self.activeTextScrollAnchorCharacter = 0;
    self.activeTextScrollAnchorViewportOffset = 0.0;
    self.activeTextBodyGeneration = 0;
    self.activeTextAttributedGeneration = 0;
    self.activeTextRunsSignature = nil;
    self.activeTextVisibleParagraphEnd = 0;
    self.activeTextRangeLayoutCount = 0;
    self.activeTextFullLayoutCount = 0;
    self.multilineLayoutBuildCount = 0;
    self.multilineLayoutFullLayoutCount = 0;
    self.draggingNodeId = 0; self.draggingNodeResourceId = -1;
    self.draggingProjectionVersion = 0; self.draggingAnchor = 0;
    self.dataTransferHoverNodeId = 0; self.dataTransferHoverResourceId = -1;
    self.dataTransferHoverNodeKind = 0;
    self.lastDrawnProjectionVersion = 0;
    self.inputScrollProxy = [[CJGuiInternalTextInputScrollHost alloc] initWithFrame:NSMakeRect(-2, -2, 1, 1)];
    self.inputScrollProxy.drawsBackground = NO;
    self.inputScrollProxy.borderType = NSNoBorder;
    self.inputScrollProxy.hasVerticalScroller = YES;
    self.inputScrollProxy.autohidesScrollers = YES;
    self.inputScrollProxy.alphaValue = 0.01;
    if (source) {
        NSSize sourceSize = source.textRect.size;
        if (!isfinite(sourceSize.width) || !isfinite(sourceSize.height) ||
            sourceSize.width <= 0.0 || sourceSize.height <= 0.0) return nil;
        // Keep the hidden scroll host at the prepared viewport size before
        // assigning its document view. NSScrollView otherwise clamps a
        // non-resizable NSTextView to the generic 1x1 private-host frame.
        self.inputScrollProxy.frame = NSMakeRect(-2, -2, sourceSize.width, sourceSize.height);
        CJGuiInternalComposableInputProxy *proxy = [[CJGuiInternalComposableInputProxy alloc]
            initWithFrame:NSMakeRect(0, 0, sourceSize.width, sourceSize.height)
            textContainer:source.container];
        if (!proxy || proxy.textContainer != source.container || proxy.layoutManager != source.layoutManager ||
            proxy.textStorage != source.storage) return nil;
        proxy.frame = NSMakeRect(0, 0, sourceSize.width, sourceSize.height);
        proxy.minSize = sourceSize;
        proxy.maxSize = sourceSize;
        proxy.textContainerInset = NSZeroSize;
        proxy.editable = node.node.isReadOnly == 0;
        proxy.selectable = YES;
        proxy.verticallyResizable = NO;
        proxy.horizontallyResizable = NO;
        proxy.drawsBackground = NO;
        proxy.alphaValue = 0.01;
        CjguiConfigurePlainTextInputProxy(proxy);
        proxy.typingAttributes = [typingAttributes copy] ?: @{};
        self.inputProxy = proxy;
    } else {
        self.inputProxy = [[CJGuiInternalComposableInputProxy alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
    }
    ((CJGuiInternalComposableInputProxy *)self.inputProxy).composableOverlay = self;
    self.inputProxy.delegate = self; self.inputProxy.drawsBackground = NO; self.inputProxy.alphaValue = 0.01;
    if (!source) self.inputProxy.editable = YES;
    self.inputProxy.selectable = YES;
    // This is a plain-text IME adapter, not a document editor surface. The
    // system's whole-document spelling/grammar/substitution passes add work
    // to every insert without contributing to the rendered projection or its
    // owner. Keep NSTextInputClient itself intact for marked text and
    // candidates, but disable those independent analysis features.
    // Undo/redo belongs to the Cangjie document owner. Retaining an AppKit
    // undo snapshot as well duplicates a long plain-text document for every
    // keystroke and creates a second, non-authoritative history.
    if (!source) {
        CjguiConfigurePlainTextInputProxy(self.inputProxy);
        self.inputProxy.textContainer.widthTracksTextView = YES;
        self.inputProxy.textContainer.lineFragmentPadding = 0.0;
        self.inputProxy.textContainer.maximumNumberOfLines = 1;
        self.inputProxy.textContainer.lineBreakMode = NSLineBreakByTruncatingTail;
        self.inputProxy.layoutManager.allowsNonContiguousLayout = YES;
        // The hidden input adapter has no pixels of its own to keep warm. Its
        // layout is requested explicitly by the composable viewport, candidate
        // and scroll paths; background realization here only competes with the
        // next input transaction.
        self.inputProxy.layoutManager.backgroundLayoutEnabled = NO;
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace = [[CJGuiInternalComposableActiveLayoutTrace alloc] init];
    self.testInputCallbackTrace = [[CJGuiInternalComposableInputCallbackTrace alloc] init];
    self.testUsesBoundedInputLayout = NO;
#endif
    self.inputScrollProxy.documentView = self.inputProxy;
    [self addSubview:self.inputScrollProxy];
    if (!source) {
        self.inputHost = [[CJGuiInternalComposableInputHost alloc] initWithFrame:NSMakeRect(-2, -2, 1, 1)];
        self.inputHost.composableOverlay = self;
        [self addSubview:self.inputHost];
        // `setNodesFromProjection` replaces this conservative initial type set
        // with the formats declared by the accepted Cangjie scene.
        [self registerForDraggedTypes:@[NSPasteboardTypeString]];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder {
    NSEvent *press = self.pressPreservingTextFocus;
    return !press || press != NSApp.currentEvent || !CjguiInputProxyIsFirstResponder(self);
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    // AppKit otherwise consumes the first click solely to activate this
    // window, before mouseDown can create its ordinary accepted-scene lease.
    // This is delivery policy only: the original event still enters the same
    // hit, focus, source, and press-admission paths. Private B graphs and
    // replaced/closed scenes are never eligible input consumers.
    CJGuiInternalSession *ctx = self.session;
    return ctx && !ctx.destroyed && !self.detachedSourcePreparation &&
        ctx.composableSceneOverlay == self && self.window == ctx.window &&
        ctx.composableSceneVersion != 0;
}
