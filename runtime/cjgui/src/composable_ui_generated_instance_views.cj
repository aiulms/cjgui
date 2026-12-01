package cjgui

import std.collection.*

// The holder controls the publication order. This owner retains live instance
// view state and candidate redeclarations until the scene settles.
class CjguiGeneratedUiInstanceViewStates {
    // ONE public viewport per stable generated instance key. It is view state,
    // not a business value: a legal reorder or an ordinary field refresh keeps
    // the human's scroll position, and two windows never share it.
    private var instanceScrollViewports: HashMap<String, CjguiComposableUiScrollViewport>
    // ONE first-pane size per stable generated split instance. The declaration's
    // `firstSize` is only the INITIAL value: once a human drags the divider the
    // view state belongs to this instance, so re-submitting the same structure
    // (or an ordinary field refresh, a theme change or a resize) cannot silently
    // overwrite the layout the person just chose.
    private var instanceSplitStates: HashMap<String, CjguiComposableUiSplitState>
    /// Per-instance ACTIVE page of every generated tab container. Like the other
    /// view states it belongs to the window instance, never to the declaration.
    private var instanceTabsStates: HashMap<String, CjguiComposableUiTabsState>
    /// Snapshot of the instance view-state tables taken when a candidate refresh
    /// begins. A candidate build CREATES view state for new keys; if that attempt
    /// is rejected the tables are restored to this snapshot, so an abandoned
    /// attempt can never leave state a later legal structure would inherit.
    private var stagedInstanceScrollViewports: ?HashMap<String, CjguiComposableUiScrollViewport> = None
    private var stagedInstanceSplitStates: ?HashMap<String, CjguiComposableUiSplitState> = None
    private var stagedInstanceTabsStates: ?HashMap<String, CjguiComposableUiTabsState> = None
    // True while a candidate refresh transaction is open. A candidate build must
    // not publish a re-declaration into an object the ACCEPTED scene is still
    // using: it stages it (see CjguiComposableUiSplitState.stageBoundsDeclaration
    // and CjguiComposableUiTabsState.stageReconcile) and only the accepted scene
    // promotes it. The staged objects are remembered so commit/rollback can settle
    // exactly the instances this attempt touched.
    private var candidateViewStateStagingActive: Bool = false
    private var candidateTouchedSplitStates: ArrayList<CjguiComposableUiSplitState> = ArrayList<CjguiComposableUiSplitState>()
    private var candidateTouchedTabsStates: ArrayList<CjguiComposableUiTabsState> = ArrayList<CjguiComposableUiTabsState>()

    init() {
        this.instanceScrollViewports = HashMap<String, CjguiComposableUiScrollViewport>()
        this.instanceSplitStates = HashMap<String, CjguiComposableUiSplitState>()
        this.instanceTabsStates = HashMap<String, CjguiComposableUiTabsState>()
    }

    func beginCandidate(): Unit {
        // The instance view-state tables are candidate STAGING too: a build may
        // create state for new keys, and a rejected attempt must give it back.
        stagedInstanceScrollViewports = Some(HashMap<String, CjguiComposableUiScrollViewport>(instanceScrollViewports))
        stagedInstanceSplitStates = Some(HashMap<String, CjguiComposableUiSplitState>(instanceSplitStates))
        stagedInstanceTabsStates = Some(HashMap<String, CjguiComposableUiTabsState>(instanceTabsStates))
        // The instance OBJECTS are shared with the accepted scene, so restoring
        // the tables alone is not enough: a re-declaration is staged on the object
        // and only the accepted scene publishes it.
        candidateViewStateStagingActive = true
        candidateTouchedSplitStates = ArrayList<CjguiComposableUiSplitState>()
        candidateTouchedTabsStates = ArrayList<CjguiComposableUiTabsState>()
    }

    func reconcileTabs(state: CjguiComposableUiTabsState, keys: ArrayList<String>,
        declaredPage: String, intoAcceptedTable: Bool): Unit {
        if (candidateViewStateStagingActive && !intoAcceptedTable) {
            // A candidate build must not publish a page reconcile into the
            // object the ACCEPTED scene is still showing: the candidate scene
            // reads the staged page, and only acceptance publishes it.
            let _ = state.stageReconcile(keys, declaredPage)
            candidateTouchedTabsStates.add(state)
        } else {
            let _ = state.reconcile(keys, declaredPage)
        }
    }

    func acceptCandidate(acceptedInstanceKeys: ArrayList<String>): Unit {
        commitStagedInstanceViewStates()
        retainInstanceViewStatesFor(acceptedInstanceKeys)
        stagedInstanceScrollViewports = None
        stagedInstanceSplitStates = None
        stagedInstanceTabsStates = None
        candidateViewStateStagingActive = false
    }

    func discardUncommittedDeclarations(): Unit {
        candidateViewStateStagingActive = false
        discardStagedInstanceViewStates()
    }

    /// The public viewport of one stable generated scroll instance. The declared
    /// offset is only the INITIAL request for a brand-new instance: after that the
    /// view state belongs to this instance, so re-submitting the same structure
    /// cannot silently reset a human's scroll position.
    func scrollViewportForInstance(key: String, initialOffset: Int64): CjguiComposableUiScrollViewport {
        if (let Some(existing) <- instanceScrollViewports.get(key)) {
            return existing
        }
        let viewport = CjguiComposableUiScrollViewport()
        viewport.requestInitialOffset(initialOffset)
        instanceScrollViewports.add(key, viewport)
        return viewport
    }

    /// The shared view state of one stable generated split instance. The declared
    /// size and both minimums only SEED a new instance; afterwards the instance
    /// owns its size, so re-submitting the same structure cannot reset the layout
    /// a person just chose. The framework's ONE size rule reads and writes this
    /// object, which is also how a real divider drag reaches the next layout
    /// without inventing a business version.
    ///
    /// `firstMinimum`/`secondMinimum` are the AUTHOR's declaration, expressed
    /// explicitly: `None` means "this description does not declare the bounds" and
    /// leaves an existing instance untouched, while `Some(0)` is a legal minimum.
    /// A declaration that was removed from the description therefore falls back to
    /// the public default at the call site instead of silently keeping an old
    /// value, and a read-only size query can never rewrite the constraints.
    func splitStateForInstance(key: String, declaredFirstSize: Int64, firstMinimum!: ?Int64 = None,
        secondMinimum!: ?Int64 = None, buildingAccepted!: Bool = true): CjguiComposableUiSplitState {
        if (let Some(existing) <- instanceSplitStates.get(key)) {
            // The instance already exists: the declaration may still have changed
            // its CONSTRAINTS, which must be consumed. The person's current size is
            // preserved and clamped by the ONE size rule on the next solve.
            if (let Some(first) <- firstMinimum) {
                let second = match (secondMinimum) {
                    case Some(value) => value
                    case None => first
                }
                if (candidateViewStateStagingActive && !buildingAccepted) {
                    // A candidate build must not publish a re-declaration into an
                    // object the ACCEPTED scene is still using.
                    existing.stageBoundsDeclaration(first, second)
                    candidateTouchedSplitStates.add(existing)
                } else {
                    existing.declareBounds(first, second)
                }
            }
            return existing
        }
        let first = match (firstMinimum) {
            case Some(value) => value
            case None => 0
        }
        let second = match (secondMinimum) {
            case Some(value) => value
            case None => first
        }
        let state = CjguiComposableUiSplitState(declaredFirstSize, first, second)
        instanceSplitStates.add(key, state)
        return state
    }

    /// The ACTIVE page of one generated tab container instance. The declaration's
    /// initial page only seeds a NEW instance; afterwards the person's page is the
    /// instance's own window view state.
    func tabsStateForInstance(key: String, declaredPage: String): CjguiComposableUiTabsState {
        if (let Some(existing) <- instanceTabsStates.get(key)) {
            return existing
        }
        let state = CjguiComposableUiTabsState(declaredPage)
        instanceTabsStates.add(key, state)
        return state
    }

    /// The first-pane size of one stable generated split instance: the declared
    /// value seeds a NEW instance, and the instance's own current size is returned
    /// afterwards. This is a READ: it declares no bounds and can therefore never
    /// rewrite the constraints of an existing instance.
    func splitSizeForInstance(key: String, declaredFirstSize: Int64): Int64 {
        return splitStateForInstance(key, declaredFirstSize).firstSize()
    }

    /// Records the size a human divider drag (or the keyboard size rule) produced
    /// for one instance. The framework/scoped split owns the ONE size rule; this
    /// only stores its result for the next build.
    func updateSplitSizeForInstance(key: String, firstSize: Int64): Unit {
        splitStateForInstance(key, firstSize).setFirstSize(firstSize)
    }

    /// Drops the view state of instances no longer present in the accepted
    /// structure, so removing or re-identifying a split releases it.
    func retainSplitSizesFor(keys: ArrayList<String>): Unit {
        retainInstanceViewStatesFor(keys)
    }

    /// Restores the instance view-state tables to the snapshot taken when the
    /// candidate refresh began, dropping everything an abandoned build created.
    /// A re-declaration staged on a SURVIVING instance is given back first: the
    /// tables are shallow copies, so restoring them alone would leave the shared
    /// object holding the candidate's declaration.
    func restoreStagedInstanceViewStates(): Unit {
        discardStagedInstanceViewStates()
        if (let Some(snapshot) <- stagedInstanceScrollViewports) {
            instanceScrollViewports = snapshot
        }
        if (let Some(snapshot) <- stagedInstanceSplitStates) {
            instanceSplitStates = snapshot
        }
        if (let Some(snapshot) <- stagedInstanceTabsStates) {
            instanceTabsStates = snapshot
        }
        stagedInstanceScrollViewports = None
        stagedInstanceSplitStates = None
        stagedInstanceTabsStates = None
        candidateViewStateStagingActive = false
    }

    /// Publishes the re-declarations this candidate staged for SURVIVING
    /// instances. Called in the same transaction that accepts the scene, so an
    /// accepted structure and its bounds/page are never observed apart.
    private func commitStagedInstanceViewStates(): Unit {
        for (state in candidateTouchedSplitStates) {
            state.commitStagedBoundsDeclaration()
        }
        for (state in candidateTouchedTabsStates) {
            state.commitStagedReconcile()
        }
        candidateTouchedSplitStates = ArrayList<CjguiComposableUiSplitState>()
        candidateTouchedTabsStates = ArrayList<CjguiComposableUiTabsState>()
    }

    /// Gives back every re-declaration this candidate staged, leaving the objects
    /// the accepted scene is still using exactly as accepted. A person's own
    /// pending selection is a LIVE value, not staged state, so it survives.
    func discardStagedInstanceViewStates(): Unit {
        for (state in candidateTouchedSplitStates) {
            state.discardStagedBoundsDeclaration()
        }
        for (state in candidateTouchedTabsStates) {
            state.discardStagedReconcile()
        }
        candidateTouchedSplitStates = ArrayList<CjguiComposableUiSplitState>()
        candidateTouchedTabsStates = ArrayList<CjguiComposableUiTabsState>()
    }

    /// Releases the per-instance view state (scroll viewports AND split sizes) of
    /// every generated instance the accepted structure no longer contains, so a
    /// removed or re-identified element leaves nothing behind for the next scene
    /// to inherit.
    func retainInstanceViewStatesFor(keys: ArrayList<String>): Unit {
        let keptViewports = HashMap<String, CjguiComposableUiScrollViewport>()
        let keptSplits = HashMap<String, CjguiComposableUiSplitState>()
        let keptTabs = HashMap<String, CjguiComposableUiTabsState>()
        for (key in keys) {
            if (let Some(viewport) <- instanceScrollViewports.get(key)) {
                keptViewports.add(key, viewport)
            }
            if (let Some(state) <- instanceSplitStates.get(key)) {
                keptSplits.add(key, state)
            }
            if (let Some(state) <- instanceTabsStates.get(key)) {
                keptTabs.add(key, state)
            }
        }
        // An instance that leaves the accepted description must not keep a staged
        // declaration armed: the object is no longer reachable through the holder,
        // but a caller may still hold the reference.
        for ((key, state) in instanceSplitStates) {
            if (keptSplits.get(key).isNone()) {
                state.discardStagedBoundsDeclaration()
            }
        }
        for ((key, state) in instanceTabsStates) {
            if (keptTabs.get(key).isNone()) {
                state.discardStagedReconcile()
            }
        }
        instanceScrollViewports = keptViewports
        instanceSplitStates = keptSplits
        instanceTabsStates = keptTabs
    }

}
