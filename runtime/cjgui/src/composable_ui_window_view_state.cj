package cjgui

import std.collection.*

/// Owns the candidate viewport/split facts and per-window reservations.
/// The window calls commit or discard at its existing scene boundary.
class CjguiWindowViewState {
    private let instanceToken: Int64
    // Public scroll viewports the layout staged candidate facts for. The window
    // is the ONE place that promotes them with the accepted scene or discards
    // them on every rejection, so an application never writes its own rollback.
    private var stagedSceneViewports: ArrayList<CjguiComposableUiScrollViewport> = ArrayList<CjguiComposableUiScrollViewport>()
    // Candidate split track facts the layout staged for the SAME attempt. They
    // are promoted with the accepted scene and discarded with a rejected one, so
    // a trial layout never widens the bounds a real divider drag is clamped to.
    private var stagedSceneSplitTracks: ArrayList<CjguiComposableUiSplitTrackFact> = ArrayList<CjguiComposableUiSplitTrackFact>()
    // Shared MUTABLE view objects (scroll viewport, split size, active tab page)
    // this window newly bound in the candidate currently in flight. Ownership is
    // validated for the WHOLE candidate and only PUBLISHED when the scene that
    // contains it is accepted, so a candidate that fails after binding one object
    // cannot leave that object claimed by a window whose scene never used it.
    private var stagedViewStateViewports: ArrayList<CjguiComposableUiScrollViewport> = ArrayList<CjguiComposableUiScrollViewport>()
    private var stagedViewStateSplits: ArrayList<CjguiComposableUiSplitState> = ArrayList<CjguiComposableUiSplitState>()
    private var stagedViewStateTabs: ArrayList<CjguiComposableUiTabsState> = ArrayList<CjguiComposableUiTabsState>()
    // The view objects the ACCEPTED structure currently binds for this window.
    // The window is their ONE release point: dropping the last reference (a
    // removed element), a startup failure and a normal close all give the objects
    // back so another window may legally take them over.
    private var ownedViewStateViewports: ArrayList<CjguiComposableUiScrollViewport> = ArrayList<CjguiComposableUiScrollViewport>()
    private var reservedCandidateViewports: ArrayList<Int64> = ArrayList<Int64>()
    private var ownedViewStateSplits: ArrayList<CjguiComposableUiSplitState> = ArrayList<CjguiComposableUiSplitState>()
    private var ownedViewStateTabs: ArrayList<CjguiComposableUiTabsState> = ArrayList<CjguiComposableUiTabsState>()
    // Monotonic stamp of the last accepted-structure walk; see
    // CjguiComposableUiSplitState.markLive.
    private var viewStateLiveStamp: Int64 = 0

    init(instanceToken: Int64) { this.instanceToken = instanceToken }

    func stageLayoutFacts(viewports: ArrayList<CjguiComposableUiScrollViewport>,
        splitTracks: ArrayList<CjguiComposableUiSplitTrackFact>): Unit {
        stagedSceneViewports = viewports
        stagedSceneSplitTracks = splitTracks
    }

    /// Promotes the candidate viewport facts of the scene the window just
    /// accepted. The offset becomes accepted only now.
    func canCommitStagedSceneViewports(): Bool {
        for (viewport in stagedSceneViewports) {
            if (!viewport.canCommitCoordinateOrigin()) { return false }
        }
        return true
    }

    /// Promotes the candidate split track facts of the same accepted scene, so a
    /// divider drag is clamped by the track that is really on screen.
    func commitStagedSceneSplitTracks(): Unit {
        for (fact in stagedSceneSplitTracks) {
            fact.state.acceptSplitTrack(fact.track, fact.handleSize, fact.firstSize)
        }
        stagedSceneSplitTracks = ArrayList<CjguiComposableUiSplitTrackFact>()
    }

    /// Drops the candidate viewport facts of a rejected/abandoned attempt.
    func discardStagedSceneViewports(): Unit {
        for (viewport in stagedSceneViewports) {
            viewport.discardStagedExtents()
        }
        stagedSceneViewports = ArrayList<CjguiComposableUiScrollViewport>()
    }

    /// Drops the candidate split track facts of a rejected/abandoned attempt, so
    /// a trial layout never becomes the bounds a real drag is measured against.
    func discardStagedSceneSplitTracks(): Unit {
        stagedSceneSplitTracks = ArrayList<CjguiComposableUiSplitTrackFact>()
    }

    /// Validates every MUTABLE view object bound by this candidate for THIS
    /// window, without publishing anything. Returns a non-empty issue when a
    /// different window already accepted a scene containing one of them: sharing
    /// a single mutable viewport/split/tab state across windows is not supported,
    /// so the candidate is refused rather than silently coupling the two windows'
    /// geometry.
    ///
    /// The objects this candidate would NEWLY claim are staged, not claimed: a
    /// later failure in the same candidate (or a rejected scene) therefore leaves
    /// no ownership behind at all, which is what lets a third window use an object
    /// that a failed candidate merely mentioned.
    func validateCandidateViewStateOwnership(node: CjguiComposableUiNode): String {
        if (let Some(viewport) <- node.scrollViewport) {
            let owner = viewport.ownerWindowToken()
            if (owner != 0 && owner != instanceToken) {
                return "cross_window_view_state_shared:scroll"
            }
            if (owner == 0) {
                let identity = viewport.viewStateIdentity()
                if (!CjguiCandidateViewportReservations.reserve(identity, instanceToken)) {
                    return "cross_window_view_state_reserved:scroll"
                }
                var retained = false
                for (value in reservedCandidateViewports) { if (value == identity) { retained = true } }
                if (!retained) { reservedCandidateViewports.add(identity) }
                stagedViewStateViewports.add(viewport)
            }
        }
        if (let Some(state) <- node.splitState) {
            let owner = state.ownerWindowToken()
            if (owner != 0 && owner != instanceToken) {
                return "cross_window_view_state_shared:split"
            }
            if (owner == 0) {
                stagedViewStateSplits.add(state)
            }
        }
        if (let Some(state) <- node.tabsState) {
            let owner = state.ownerWindowToken()
            if (owner != 0 && owner != instanceToken) {
                return "cross_window_view_state_shared:tabs"
            }
            if (owner == 0) {
                stagedViewStateTabs.add(state)
            }
        }
        for (child in node.children()) {
            let issue = validateCandidateViewStateOwnership(child)
            if (issue.size > 0) {
                return issue
            }
        }
        return ""
    }

    /// Publishes the ownership this candidate staged, in the same transaction that
    /// accepts the scene containing those objects. `claimOwner` is idempotent, so
    /// the same object reached twice by the walk is harmless.
    func commitCandidateViewStateOwnership(): Unit {
        for (viewport in stagedViewStateViewports) {
            let _ = viewport.claimOwner(instanceToken)
        }
        for (state in stagedViewStateSplits) {
            let _ = state.claimOwner(instanceToken)
        }
        for (state in stagedViewStateTabs) {
            let _ = state.claimOwner(instanceToken)
        }
        discardStagedViewStateOwnership()
    }

    /// Drops the ownership this candidate staged. Nothing was published, so no
    /// accepted object and no other window's right is touched.
    func discardStagedViewStateOwnership(): Unit {
        for (identity in reservedCandidateViewports) {
            CjguiCandidateViewportReservations.release(identity, instanceToken)
        }
        reservedCandidateViewports.clear()
        stagedViewStateViewports = ArrayList<CjguiComposableUiScrollViewport>()
        stagedViewStateSplits = ArrayList<CjguiComposableUiSplitState>()
        stagedViewStateTabs = ArrayList<CjguiComposableUiTabsState>()
    }

    /// Recomputes which view objects this window still references from the
    /// ACCEPTED scene, and gives back the ones it no longer references (a removed
    /// or re-identified element). The object list is rebuilt from the walk, so
    /// repeated refreshes cannot accumulate stale ownership.
    func reconcileOwnedViewStateAfterAcceptance(root: CjguiComposableUiNode): Unit {
        viewStateLiveStamp += 1
        let stamp = viewStateLiveStamp
        let previousViewports = ownedViewStateViewports
        let previousSplits = ownedViewStateSplits
        let previousTabs = ownedViewStateTabs
        ownedViewStateViewports = ArrayList<CjguiComposableUiScrollViewport>()
        ownedViewStateSplits = ArrayList<CjguiComposableUiSplitState>()
        ownedViewStateTabs = ArrayList<CjguiComposableUiTabsState>()
        collectOwnedViewStateObjects(root, stamp)
        for (viewport in previousViewports) {
            if (viewport.liveStamp() != stamp) {
                let _ = viewport.releaseOwner(instanceToken)
            }
        }
        for (state in previousSplits) {
            if (state.liveStamp() != stamp) {
                let _ = state.releaseOwner(instanceToken)
            }
        }
        for (state in previousTabs) {
            if (state.liveStamp() != stamp) {
                let _ = state.releaseOwner(instanceToken)
            }
        }
    }

    private func collectOwnedViewStateObjects(node: CjguiComposableUiNode, stamp: Int64): Unit {
        if (let Some(viewport) <- node.scrollViewport) {
            if (viewport.ownerWindowToken() == instanceToken) {
                viewport.markLive(stamp)
                ownedViewStateViewports.add(viewport)
            }
        }
        if (let Some(state) <- node.splitState) {
            if (state.ownerWindowToken() == instanceToken) {
                state.markLive(stamp)
                ownedViewStateSplits.add(state)
            }
        }
        if (let Some(state) <- node.tabsState) {
            if (state.ownerWindowToken() == instanceToken) {
                state.markLive(stamp)
                ownedViewStateTabs.add(state)
            }
        }
        for (child in node.children()) {
            collectOwnedViewStateObjects(child, stamp)
        }
    }

    /// Gives every view object this window owns back (startup failure, normal
    /// close, session discard). Releasing twice is a no-op, so a repeated call is
    /// safe.
    func releaseOwnedViewStateOwnership(): Unit {
        discardStagedViewStateOwnership()
        for (viewport in ownedViewStateViewports) {
            let _ = viewport.releaseOwner(instanceToken)
        }
        for (state in ownedViewStateSplits) {
            let _ = state.releaseOwner(instanceToken)
        }
        for (state in ownedViewStateTabs) {
            let _ = state.releaseOwner(instanceToken)
        }
        ownedViewStateViewports = ArrayList<CjguiComposableUiScrollViewport>()
        ownedViewStateSplits = ArrayList<CjguiComposableUiSplitState>()
        ownedViewStateTabs = ArrayList<CjguiComposableUiTabsState>()
    }

    func stagedScrollOriginHandoffPending(): Bool {
        for (viewport in stagedSceneViewports) {
            if (viewport.pendingOriginAnchor().isSome()) { return true }
        }
        return false
    }

    func commitStagedSceneViewports(): Unit {
        for (viewport in stagedSceneViewports) {
            viewport.commitStagedExtents()
        }
        stagedSceneViewports = ArrayList<CjguiComposableUiScrollViewport>()
    }

    func publishAcceptedLayout(root: CjguiComposableUiNode, pointerInput: CjguiWindowPointerInput): Unit {
        commitStagedSceneViewports()
        pointerInput.retireAcceptedDragViewport()
        commitStagedSceneSplitTracks()
        root.acceptPreparedLayoutInputs()
        commitCandidateViewStateOwnership()
        reconcileOwnedViewStateAfterAcceptance(root)
    }

    func discardStagedLayoutFacts(): Unit {
        discardStagedSceneViewports()
        discardStagedSceneSplitTracks()
    }

    func discardCandidateLayout(): Unit {
        discardStagedLayoutFacts()
        discardStagedViewStateOwnership()
    }


    func preparedViewportBasisMatches(candidate: CjguiComposableUiPreparedCandidate,
        pendingWheels: ?Iterable<CjguiWheelViewportRequest>): Bool {
        // A's immutable layout basis remains untouched. Only the separate
        // demand record can cross request generations, through admitted wheels.
        // Once live demand matches that chain, check the frozen tree against
        // A's exact origin for each advanced viewport. All other inputs stay strict.
        let admittedViewportOrigins = ArrayList<CjguiStaticLayoutViewportBasis>()
        for (index in 0..candidate.viewportDemandBases.size) {
            let basis = candidate.viewportDemandBases[index]
            var expected = basis
            if (let Some(requests) <- pendingWheels) {
                for (request in requests) {
                    if (request.before.viewport.viewStateIdentity() == basis.viewport.viewStateIdentity()) {
                        if (request.before.generation != expected.generation || request.before.offset != expected.offset) {
                            return false
                        }
                        expected = request.after
                    }
                }
            }
            if (basis.viewport.requestGeneration() != expected.generation || basis.viewport.offset() != expected.offset ||
                (basis.viewport.ownerWindowToken() != instanceToken &&
                    !(basis.viewport.ownerWindowToken() == 0 && CjguiCandidateViewportReservations.matches(
                        basis.viewport.viewStateIdentity(), instanceToken)))) {
                return false
            }
            let origin = candidate.viewportBases[index]
            if (origin.generation != expected.generation || origin.offset != expected.offset) {
                admittedViewportOrigins.add(origin)
            }
        }
        return candidate.root.preparedLayoutInputsMatch(admittedViewportOrigins: admittedViewportOrigins)
    }


    func collectStaticLayoutViewportBases(node: CjguiComposableUiNode,
        values: ArrayList<CjguiStaticLayoutViewportBasis>): Unit {
        if (let Some(viewport) <- node.scrollViewport) { values.add(CjguiStaticLayoutViewportBasis(viewport)) }
        for (child in node.children()) { collectStaticLayoutViewportBases(child, values) }
    }

}
