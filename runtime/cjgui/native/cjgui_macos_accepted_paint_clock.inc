// Accepted-paint display opportunities and retiring display-link ownership.

- (void)scheduleAcceptedScenePresent {
    if (self.detachedSourcePreparation) return;
    if (!self.session || self.session.destroyed) return;
    self.acceptedScenePresentScheduled = YES;
    [self armAcceptedScenePresent];
}
- (void)armAcceptedScenePresent {
    if (@available(macOS 14.0, *)) {
        // AppKit follows this view between displays and suppresses callbacks
        // while hidden/offscreen. Only dirty accepted paint needs a tick.
        if (!self.window || !self.acceptedScenePresentScheduled) return;
        if (!self.acceptedPaintDisplayLink) {
            CjguiAcceptedPaintDisplayTarget *target = [CjguiAcceptedPaintDisplayTarget new];
            target.overlay = self;
            self.acceptedPaintDisplayLink = [self displayLinkWithTarget:target selector:@selector(displayTick:)];
            [self.acceptedPaintDisplayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        }
        self.acceptedPaintDisplayLink.paused = NO;
        return;
    }
    // Preserve support for older AppKit without raising the deployment floor.
    // Its one pending wake is distinct from dirty paint, which survives errors.
    if (self.acceptedPaintFallbackScheduled) return;
    self.acceptedPaintFallbackScheduled = YES;
    uint64_t token = self.session.rendererSessionToken;
    uint64_t generation = self.session.sessionGeneration;
    __weak CJGuiInternalComposableSceneOverlay *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        CJGuiInternalComposableSceneOverlay *overlay = weakSelf;
        if (!overlay) return;
        overlay.acceptedPaintFallbackScheduled = NO;
        CJGuiInternalSession *live = CjguiLookupSession(token);
        if (!live || live.destroyed || live.sessionGeneration != generation ||
            live.composableSceneOverlay != overlay || !live.view) return;
        [overlay presentAcceptedSceneIfNeeded];
    });
}
- (void)presentAcceptedSceneIfNeeded {
    CJGuiInternalSession *live = CjguiLookupSession(self.session.rendererSessionToken);
    if (!live || live != self.session || live.destroyed || live.closeRequested ||
        live.composableSceneOverlay != self || !live.view || self.detachedSourcePreparation) {
        [self stopAcceptedScenePresent]; return;
    }
    if (self.acceptedScenePresentScheduled) {
        // Accepted viewport, selection/caret paint and derived glyph textures
        // share one display opportunity. This never promotes a candidate or
        // changes its input receipt. Keep acquisition/encode/commit on main
        // and in the existing phase accounting; only commit consumes dirty.
        CjguiInternalRendererClearColor clear = { 0.08, 0.16, 0.20, 1.0 };
        uint64_t span = CjguiFrameCallBegin(live, 387);
        self.acceptedPaintAcquisitionMode=YES;
        (void)cjgui_internal_renderer_present_clear(live.rendererSessionToken, &clear, NULL);
        self.acceptedPaintAcquisitionMode=NO;
        CjguiFrameCallEnd(live, 387, span);
    }
    if (@available(macOS 14.0, *))
        self.acceptedPaintDisplayLink.paused =
            !self.acceptedScenePresentScheduled && !self.acceptedPaintBeforeTick;
}
- (void)stopAcceptedScenePresent {
    self.acceptedScenePresentScheduled = NO;
    self.acceptedPaintBeforeTick = NO;
    if (@available(macOS 14.0, *)) {
        [self.acceptedPaintDisplayLink invalidate];
        self.acceptedPaintDisplayLink = nil;
    }
}
