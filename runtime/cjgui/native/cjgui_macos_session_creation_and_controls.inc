// ---- ABI: create ----

// Keep creation's caller turn immutable across the same main hop. These are
// opt-in fixed-ring observations; they introduce no formatter, sampler watch,
// event pump, or different resource/installation path.
static uint64_t CjguiRendererCreatePhase(uint64_t turn, uint32_t kind,
    uint32_t phase, uint64_t span) {
    if (!CjguiOwnerPhaseTraceEnabled()) return 0;
    return CjguiOwnerTraceAppend(kind, 0, turn, 0, 0, UINT64_MAX, phase, span);
}

static uint64_t CjguiRendererCreate(const CjguiInternalRendererConfig *config,
    CjguiInternalRendererStatus *outStatus, uint64_t traceTurn) {
    if (outStatus) {
        *outStatus = CJGUI_INTERNAL_RENDERER_OK;
    }

    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        __block uint64_t token = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(0, 0, 390, ^{
            token = CjguiRendererCreate(config, &status, traceTurn);
        });
        if (outStatus) *outStatus = status;
        return token;
    }

    @autoreleasepool {
        NSLog(@"cjgui: bridge init");

        NSApplication *app = nil;
        uint64_t appPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 391, 0);
        CjguiInternalRendererStatus appStatus = CjguiEnsureApp(&app);
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 391, appPhase);
        if (appStatus != CJGUI_INTERNAL_RENDERER_OK) {
            if (outStatus) *outStatus = appStatus;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }

        uint64_t devicePhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 392, 0);
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 392, devicePhase);
        if (!device) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        NSLog(@"cjgui: capability check: metal device ok");

        uint64_t queuePhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 393, 0);
        id<MTLCommandQueue> commandQueue = [device newCommandQueue];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 393, queuePhase);
        if (!commandQueue) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_METAL_COMMAND_QUEUE_UNAVAILABLE;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        NSLog(@"cjgui: capability check: command queue ok");

        uint32_t width = config ? config->windowWidth : 0;
        uint32_t height = config ? config->windowHeight : 0;
        if (width == 0) width = 720;
        if (height == 0) height = 420;

        NSRect frame = NSMakeRect(0, 0, (CGFloat)width, (CGFloat)height);
        NSUInteger style = NSWindowStyleMaskTitled |
                           NSWindowStyleMaskClosable |
                           NSWindowStyleMaskMiniaturizable |
                           NSWindowStyleMaskResizable;

        uint64_t windowPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 394, 0);
        CJGuiInternalWindow *window = [[CJGuiInternalWindow alloc] initWithContentRect:frame
                                                       styleMask:style
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 394, windowPhase);
        if (!window) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        window.opaque = NO;
        window.backgroundColor = NSColor.clearColor;
        [window setAcceptsMouseMovedEvents:YES];
        [window setReleasedWhenClosed:NO];
        [window center];
        CjguiPlaceNewWindowWithoutObscuringVisibleSibling(window);
        [window setTitle:@"CJGUI Shared Operation"];
        NSLog(@"cjgui: window created");

        uint64_t viewPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 395, 0);
        CJGuiInternalMetalView *view = [[CJGuiInternalMetalView alloc]
            initWithFrame:frame device:device commandQueue:commandQueue];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 395, viewPhase);
        if (!view) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }

        uint64_t hostPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 396, 0);
        NSView *contentHost = [[NSView alloc] initWithFrame:frame];
        contentHost.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        NSView *opaqueFallback = [[NSView alloc] initWithFrame:contentHost.bounds];
        opaqueFallback.wantsLayer = YES;
        opaqueFallback.layer.opaque = YES;
        opaqueFallback.layer.backgroundColor = [NSColor colorWithCalibratedRed:0.08 green:0.16 blue:0.20 alpha:1.0].CGColor;
        opaqueFallback.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [contentHost addSubview:opaqueFallback];
        NSVisualEffectView *materialView = [[NSVisualEffectView alloc] initWithFrame:contentHost.bounds];
        if (materialView) {
            materialView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
            materialView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
            materialView.state = NSVisualEffectStateFollowsWindowActiveState;
            materialView.material = NSVisualEffectMaterialUnderWindowBackground;
            materialView.hidden = YES;
            [contentHost addSubview:materialView];
        }
        view.frame = contentHost.bounds;
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [contentHost addSubview:view];
        [window setContentView:contentHost];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 396, hostPhase);
        NSLog(@"cjgui: metal setup complete");
        if (getenv("CJGUI_OWNED_POINTER_TRACE")) {
            NSPoint zero=[window convertPointToScreen:NSZeroPoint];
            NSPoint content=[contentHost convertPoint:NSZeroPoint toView:nil];
            NSRect wf=window.frame;
            fprintf(stderr,"CJGUI_OWNED_WINDOW_GEOMETRY pid=%d window=%ld frame_x=%.3f frame_y=%.3f frame_w=%.3f frame_h=%.3f base_x=%.3f base_y=%.3f content_x=%.3f content_y=%.3f quartz_top=%.3f renderer_limit=40\n",
                getpid(),(long)window.windowNumber,wf.origin.x,wf.origin.y,wf.size.width,wf.size.height,
                zero.x,zero.y,content.x,content.y,NSMaxY(NSScreen.screens.firstObject.frame));
        }


        uint64_t showPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 397, 0);
        [window makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 397, showPhase);

        uint64_t sessionPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 398, 0);
        @try {
        CJGuiInternalSession *session = [[CJGuiInternalSession alloc] init];
        session.app = app;
        session.window = window;
        window.cjguiSession = session;
        session.view = view;
        session.windowContentHost = contentHost;
        session.windowMaterialView = materialView;
        session.windowOpaqueFallbackView = opaqueFallback;
        session.windowBackgroundAcceptedSceneVersion = 0;
        session.windowBackgroundRequestedMode = 0;
        session.windowBackgroundColorScheme = CjguiWindowColorSchemeForAppearance(app.effectiveAppearance);
        CjguiSetWindowBackgroundScheme(session, session.windowBackgroundColorScheme);
        session.windowBackgroundActualMode = 0;
        session.windowBackgroundFallbackReason = 0;
        session.windowBackgroundCompletion = 0;
        session.windowBackgroundBackend = materialView ? 1 : 0;
        session.windowBackgroundReduceTransparency = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
        session.windowBackgroundWindowActive = window.isKeyWindow && app.isActive;
        view.sessionToken = session.rendererSessionToken;
        session.device = device;
        session.commandQueue = commandQueue;
        session.composableImageDomain = CjguiAcquireComposableImageDomain(app, device);
        if (!session.composableImageDomain) {
            [view invalidateBridgeResources];
            [window close];
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        [window setDelegate:session];
        // A screen move may leave point bounds unchanged while the backing
        // scale changes. That transition needs the same Cangjie scene/derived
        // resource transaction as an ordinary resize; render-time drawable
        // updates alone would retain text rasterized at the former scale.
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                 selector:@selector(windowDidChangeBackingProperties:)
                                                     name:NSWindowDidChangeBackingPropertiesNotification
                                                   object:window];
        [[NSWorkspace.sharedWorkspace notificationCenter] addObserver:session
             selector:@selector(windowBackgroundEnvironmentDidChange:)
                 name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(windowBackgroundEnvironmentDidChange:)
                                                      name:NSApplicationDidBecomeActiveNotification object:app];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(windowBackgroundEnvironmentDidChange:)
                                                      name:NSApplicationDidResignActiveNotification object:app];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(applicationVisibilityDidChange:)
                                                      name:NSApplicationDidHideNotification object:app];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(applicationVisibilityDidChange:)
                                                      name:NSApplicationDidUnhideNotification object:app];
        objc_setAssociatedObject(window, &CJGuiSessionWindowAssociationKey,
                                 session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        uint64_t token = CjguiAllocateSession(session);
        if (token == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            // Table full: tear down the freshly created resources.
            [view invalidateBridgeResources];
            [window setDelegate:nil];
            [window close];
            objc_setAssociatedObject(window, &CJGuiSessionWindowAssociationKey, nil,
                                     OBJC_ASSOCIATION_ASSIGN);
            CjguiReleaseComposableImageDomain(session);
            session.composableImageDomain = nil;
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_SESSION_TABLE_FULL;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        CjguiImageDomainRetainSession(session.composableImageDomain);
        CjguiPublishWindowBackgroundSnapshot(session);
        CjguiPublishViewportSnapshot(session);

        return token;
        } @finally {
            CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 398, sessionPhase);
        }
    }
}

uint64_t cjgui_internal_renderer_create(const CjguiInternalRendererConfig *config,
    CjguiInternalRendererStatus *outStatus) {
    return CjguiRendererCreate(config, outStatus,
        CjguiOwnerTraceCurrentTurn());
}

// ---- ABI: window title ----

static CjguiInternalRendererStatus
CjguiSetWindowTitleOnMain(uint64_t session, const char *title) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || !title || title[0] == '\0') {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *value = [NSString stringWithUTF8String:title];
    if (!value || value.length == 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [ctx.window setTitle:value];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_window_title(uint64_t session, const char *title) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiSetWindowTitleOnMain(session, title);
        });
        return status;
    }
    return CjguiSetWindowTitleOnMain(session, title);
}

// ---- ABI: narrow user-assistance bridge (experimental) ----

static CjguiInternalRendererStatus
CjguiChooseDirectoryOnMain(uint64_t session, char *out_path, uint32_t capacity, uint8_t *out_chosen) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!out_path || capacity == 0 || !out_chosen) {
        return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    }
    *out_chosen = 0;
    out_path[0] = '\0';
    // A panel opened while the application is inactive can be presented behind
    // another app, together with its first-use folder-consent alert. The host
    // then sits in an unanswered modal session, which blocks its own input and
    // hides its accessibility tree until the panel is found. Activate and key
    // the host first so the panel and any consent alert are in front of it.
    [NSApp activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = YES;
    panel.allowsMultipleSelection = NO;
    panel.prompt = @"选择项目目录";
    if (getenv("CJGUI_DIRECTORY_PANEL_TRACE"))
        fprintf(stderr, "CJGUI_DIRECTORY_PANEL stage=open active=%d window_key=%d\n",
                NSApp.isActive ? 1 : 0, ctx.window.isKeyWindow ? 1 : 0);
    NSModalResponse response = [panel runModal];
    // Return keyboard focus to the host window: a cancelled or failed panel can
    // otherwise leave the application without a key window, so later typing
    // reaches no text field even though the process and rendering stay alive.
    [NSApp activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    BOOL chosen = response == NSModalResponseOK && panel.URL.path.length > 0;
    if (getenv("CJGUI_DIRECTORY_PANEL_TRACE"))
        fprintf(stderr, "CJGUI_DIRECTORY_PANEL stage=close chosen=%d active=%d window_key=%d\n",
                chosen ? 1 : 0, NSApp.isActive ? 1 : 0, ctx.window.isKeyWindow ? 1 : 0);
    if (!chosen) {
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    const char *utf8 = panel.URL.fileSystemRepresentation;
    size_t length = strlen(utf8);
    if (length + 1 > (size_t)capacity) {
        return CJGUI_INTERNAL_RENDERER_BUFFER_TOO_SMALL;
    }
    memcpy(out_path, utf8, length + 1);
    *out_chosen = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_choose_directory(uint64_t session,
                                         char *out_path,
                                         uint32_t capacity,
                                         uint8_t *out_chosen) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiChooseDirectoryOnMain(session, out_path, capacity, out_chosen);
        });
        return status;
    }
    return CjguiChooseDirectoryOnMain(session, out_path, capacity, out_chosen);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_copy_to_pasteboard(const char *text) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiCopyToPasteboardOnMain(text, nil);
        });
        return status;
    }
    return CjguiCopyToPasteboardOnMain(text, nil);
}


int32_t
cjgui_internal_renderer_set_composable_range_edit_delta(uint64_t session, int32_t enabled) {
    // The flag is read by the main-thread text delegate, so follow the same
    // main-thread contract as the other session setters: a caller on another
    // thread is served through one main-queue hop when dispatching is enabled,
    // and refused explicitly when it is not.
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block int32_t status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *resolved = CjguiLookupSession(session);
            if (!resolved) {
                status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
                return;
            }
            resolved.rangeTextEditDeltaDeliveryEnabled = enabled != 0;
            status = CJGUI_INTERNAL_RENDERER_OK;
        });
        return status;
    }
    CJGuiInternalSession *resolved = CjguiLookupSession(session);
    if (!resolved) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    resolved.rangeTextEditDeltaDeliveryEnabled = enabled != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_owned_text_session(uint64_t session, uint64_t nodeId,
                                                          int64_t resourceId, uint32_t nodeKind,
                                                          uint64_t bindingEpoch, uint32_t enabled) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_composable_owned_text_session(session, nodeId, resourceId,
                                                                               nodeKind, bindingEpoch, enabled);
        });
        return status;
    }
    CJGuiInternalSession *resolved = CjguiLookupSession(session);
    if (!resolved) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    BOOL bindingChanged = resolved.ownedTextSessionBindingEpoch != bindingEpoch ||
        resolved.ownedTextSessionEnabled != (enabled != 0) ||
        (enabled && (resolved.ownedTextSessionNodeId != nodeId ||
                     resolved.ownedTextSessionResourceId != resourceId ||
                     resolved.ownedTextSessionNodeKind != nodeKind));
    if (enabled) {
        if (nodeId == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            resolved.ownedTextSourceNodeId = nodeId;
            resolved.ownedTextSourceResourceId = resourceId;
            resolved.ownedTextSourceNodeKind = nodeKind;
        }
        resolved.ownedTextSessionEnabled = YES;
        resolved.ownedTextSessionNodeId = nodeId;
        resolved.ownedTextSessionResourceId = resourceId;
        resolved.ownedTextSessionNodeKind = nodeKind;
        resolved.ownedTextSessionBindingEpoch = bindingEpoch;
    } else {
        resolved.ownedTextSourceNodeId = 0;
        resolved.ownedTextSourceResourceId = -1;
        resolved.ownedTextSourceNodeKind = 0;
        resolved.ownedTextSessionEnabled = NO;
        resolved.ownedTextSessionNodeId = 0;
        resolved.ownedTextSessionResourceId = -1;
        resolved.ownedTextSessionNodeKind = 0;
        resolved.ownedTextSessionBindingEpoch = bindingEpoch;
    }
    if (bindingChanged) {
        resolved.residentTextSource = nil;
        [resolved.composableSceneOverlay resetCaretBlink];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_context_menu_guard(uint64_t session, uint64_t sceneVersion,
    uint64_t layerScope, uint64_t requestId, uint64_t layerNodeId, int64_t resourceId,
    uint32_t nodeKind, int64_t x, int64_t y, int64_t width, int64_t height, uint32_t enabled) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_composable_context_menu_guard(session, sceneVersion,
                layerScope, requestId, layerNodeId, resourceId, nodeKind, x, y, width, height, enabled);
        });
        return status;
    }
    CJGuiInternalSession *resolved = CjguiLookupSession(session);
    if (!resolved) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!enabled) {
        // A delayed close for an older request must never withdraw the new
        // accepted menu's outside-click guard.
        if (resolved.composableContextMenuGuardRequestId == requestId) {
            resolved.composableContextMenuGuardEnabled = NO;
            resolved.composableContextMenuReturnRows = nil;
            resolved.composableContextMenuGuardLayerIdentity = nil;
            resolved.composableContextMenuGuardSourceTransfer = 0;
            resolved.composableContextMenuGuardSceneVersion = 0;
            resolved.composableContextMenuGuardLayerScope = 0;
            resolved.composableContextMenuGuardRequestId = 0;
            resolved.composableContextMenuGuardLayerNodeId = 0;
            resolved.composableContextMenuGuardResourceId = -1;
            resolved.composableContextMenuGuardNodeKind = 0;
            resolved.composableContextMenuGuardBounds = NSZeroRect;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (sceneVersion != resolved.composableSceneVersion) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (requestId == 0 || layerScope == 0 || layerNodeId == 0 || width <= 0 || height <= 0 ||
        !resolved.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *layer = nil;
    for (CJGuiInternalComposableSceneNode *node in resolved.composableSceneOverlay.nodes) {
        if (node.node.nodeId == layerNodeId && node.node.resourceId == resourceId &&
            node.node.nodeKind == nodeKind && node.node.inputScope == layerScope) {
            layer = node;
            break;
        }
    }
    if (!layer) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    if (resolved.composableContextMenuGuardRequestId != requestId ||
        ![resolved.composableContextMenuGuardLayerIdentity matchesNode:layer]) {
        resolved.composableContextMenuReturnRows = nil;
        resolved.composableContextMenuGuardSourceTransfer = 0;
        resolved.composableContextMenuGuardLayerIdentity = [[CjguiContextMenuProjectedIdentity alloc] initWithNode:layer];
    }
    resolved.composableContextMenuGuardSceneVersion = sceneVersion;
    resolved.composableContextMenuGuardLayerScope = layerScope;
    resolved.composableContextMenuGuardRequestId = requestId;
    resolved.composableContextMenuGuardLayerNodeId = layerNodeId;
    resolved.composableContextMenuGuardResourceId = resourceId;
    resolved.composableContextMenuGuardNodeKind = nodeKind;
    resolved.composableContextMenuGuardBounds = NSMakeRect((CGFloat)x, (CGFloat)y, (CGFloat)width, (CGFloat)height);
    resolved.composableContextMenuGuardEnabled = YES;
    // Diagnostic coordinate bridge for real CGEvent acceptance. The view's
    // local origin is the accepted host viewport origin; convert through the
    // actual overlay window instead of estimating from an accessibility frame
    // or the title bar. AppKit screen coordinates are bottom-left based, while
    // CG mouse coordinates use the primary display's top-left origin.
    CJGuiInternalComposableSceneOverlay *overlay = resolved.composableSceneOverlay;
    NSPoint windowOrigin = [overlay convertPoint:NSMakePoint(0.0, 0.0) toView:nil];
    NSPoint cocoaScreenOrigin = overlay.window ? [overlay.window convertPointToScreen:windowOrigin] : NSZeroPoint;
    NSScreen *primaryScreen = NSScreen.mainScreen;
    CGFloat primaryMaxY = primaryScreen ? NSMaxY(primaryScreen.frame) : 0.0;
    CGFloat cgScreenY = primaryMaxY - cocoaScreenOrigin.y;
    NSLog(@"CJGUI_CONTEXT_MENU_SCREEN request_id=%llu session=%llu scene=%llu viewport_screen=%.3f,%.3f",
          (unsigned long long)requestId, (unsigned long long)resolved.rendererSessionToken,
          (unsigned long long)sceneVersion, cocoaScreenOrigin.x, cgScreenY);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_context_menu_return_rows(
    uint64_t session, uint64_t sceneVersion, uint64_t menuRequestId,
    const uint64_t *nodeIds, uint32_t count) {
    if (!menuRequestId || count > 64 || (count && !nodeIds))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSMutableSet<NSNumber *> *rows = [NSMutableSet setWithCapacity:count];
    for (uint32_t i = 0; i < count; ++i) {
        NSNumber *rowId = @(nodeIds[i]);
        if (!nodeIds[i] || [rows containsObject:rowId]) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        [rows addObject:rowId];
    }
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableContextMenuGuardEnabled || ctx.composableSceneVersion != sceneVersion ||
            ctx.composableContextMenuGuardSceneVersion != sceneVersion ||
            ctx.composableContextMenuGuardRequestId != menuRequestId) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSMutableDictionary<NSNumber *, CjguiContextMenuProjectedIdentity *> *accepted =
            [NSMutableDictionary dictionaryWithCapacity:count];
        for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
            NSNumber *rowId = @(node.node.nodeId);
            if (![rows containsObject:rowId]) continue;
            if (accepted[rowId] || !node.node.isInteractive || node.node.isReadOnly ||
                node.node.inputScope != ctx.composableContextMenuGuardLayerScope ||
                node.node.nodeId == ctx.composableContextMenuGuardLayerNodeId ||
                !CjguiComposableNodeIsPressable(node.node.nodeKind) ||
                node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            accepted[rowId] = [[CjguiContextMenuProjectedIdentity alloc] initWithNode:node];
        }
        if (accepted.count != rows.count) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        // Refreshing this declaration may change the rows. It cannot move
        // an existing request's original text authority to a new document.
        CjguiInstalledRangeState *source = ctx.installedRangeBasis;
        if (accepted.count && !ctx.composableContextMenuGuardSourceTransfer &&
            source.hasReceipt && source.selectionTransferId == ctx.selectionReceiptTransferId)
            ctx.composableContextMenuGuardSourceTransfer = source.selectionTransferId;
        ctx.composableContextMenuReturnRows = accepted;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
