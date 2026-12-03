package cjgui

import std.collection.*

/// Restores focus and its selection after an accepted scene, with no retained geometry snapshot.
class CjguiWindowAcceptedFocusRestoration {
    private let navigation: CjguiWindowFocusNavigation
    private let restoration: CjguiWindowSelectionRestoreLifecycle
    private let focusTrace: CjguiWindowFocusScrollTracer
    private let lifetime: CjguiWindowNativeLifetime
    private let turns: CjguiWindowOwnerTurns
    private let refresh: CjguiWindowRefreshState
    private let focus: CjguiWindowFocusState

    init(navigation: CjguiWindowFocusNavigation, restoration: CjguiWindowSelectionRestoreLifecycle,
        focusTrace: CjguiWindowFocusScrollTracer, lifetime: CjguiWindowNativeLifetime,
        turns: CjguiWindowOwnerTurns, refresh: CjguiWindowRefreshState, focus: CjguiWindowFocusState) {
        this.navigation = navigation; this.restoration = restoration; this.focusTrace = focusTrace
        this.lifetime = lifetime; this.turns = turns; this.refresh = refresh; this.focus = focus
    }

    func restore(root: CjguiComposableUiNode, paintScene: CjguiComposableUiScene,
        previous: CjguiComposableUiScene, offsets: ?ArrayList<(CjguiComposableUiScrollViewport, Int64)>,
        declaredVersion: Int64, modalReturn: ?CjguiCandidateModalReturn, authorFocusSuperseded: Bool,
        traceModalAcceptance: Bool, geometry: CjguiWindowGeometryVersions, reading: CjguiWindowReadingLayoutFocus,
        requests: CjguiWindowFocusRequests, projectionRefresh: CjguiWindowProjectionRefresh,
        submission: CjguiWindowSelectionSubmission): Unit {
        let span = turns.beginOwnerTracePhase(105u32)
        if (!lifetime.hasCloseIntent && modalReturn.isNone() && !authorFocusSuperseded) {
            if (focusTrace.isFocusScrollEnabled()) {
                focusTrace.traceFocusScrollScene("restore_before", paintScene, root, lifetime.windowIdentity,
                    lifetime.sessionToken, cjguiFocusScrollTurnIdentity(turns.budget), refresh.epoch,
                    focus.nodeId, focus.resourceId, focus.nodeKind)
            }
            restoration.restoreFocusAfterAcceptedScene(previous, offsets, declaredVersion, reading, requests,
                navigation, projectionRefresh, refresh, focusTrace)
            focusTrace.traceViewportCommit("after_focus", paintScene, previous.version, -1, lifetime.windowIdentity,
                lifetime.sessionToken, geometry.layoutVersionForGeometry(), focus.nodeId, focus.resourceId, focus.nodeKind)
            if (focusTrace.isFocusScrollEnabled()) {
                focusTrace.traceFocusScrollScene("restore_after", paintScene, root, lifetime.windowIdentity,
                    lifetime.sessionToken, cjguiFocusScrollTurnIdentity(turns.budget), refresh.epoch,
                    focus.nodeId, focus.resourceId, focus.nodeKind)
            }
            if (restoration.admitOwnedRestoreAfterAcceptedScene(refresh, projectionRefresh)) { submission.pump() }
        }
        if (traceModalAcceptance) {
            restoration.traceModalReturn("accept_fallback_after",
                "candidate=${paintScene.version} atomic=${modalReturn.isSome()}")
        }
        turns.endOwnerTracePhase(105u32, span)
    }
}
