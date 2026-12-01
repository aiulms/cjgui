package cjgui

import std.collection.*
import std.sync.*

/// Allocates the lifetime identity of one shared view-state object (scroll
/// viewport, split size, active tab page). The identity is what lets a window
/// release exactly the objects its accepted structure no longer references
/// without depending on language-level reference equality.
class CjguiComposableUiViewStateAllocator {
    private static let allocationLock = Mutex()
    private static var nextIdentity: Int64 = 1

    public static func allocate(): Int64 {
        return synchronized(CjguiComposableUiViewStateAllocator.allocationLock) {
            let identity = CjguiComposableUiViewStateAllocator.nextIdentity
            CjguiComposableUiViewStateAllocator.nextIdentity += 1
            return identity
        }
    }
}

/// Cangjie-owned view state for ONE generated split instance: the first pane's
/// current size plus both minimums. The declaration only SEEDS it; after that the
/// framework's single size rule (divider drag and keyboard) updates it, so
/// re-submitting the same structure, a theme change or a resize never silently
/// resets the layout a person just chose.
///
/// Stability: experimental. Together with the public scroll viewport this is the
/// minimal seam that lets a generated split share ONE view state with the window;
/// the shape may change, and it is never a business write permission.
public class CjguiComposableUiSplitState {
    // Per-window view state: see CjguiComposableUiScrollViewport.claimOwner.
    private var ownerWindowTokenValue: Int64 = 0
    // Lifetime identity of this view-state object. Two references are the same
    // object exactly when their identities are equal, which is what lets a window
    // release the objects its accepted structure no longer references without
    // depending on language-level reference equality.
    private let viewStateIdentityValue: Int64 = CjguiComposableUiViewStateAllocator.allocate()
    // Generation stamp of the last accepted-structure walk that saw this object.
    private var liveStampValue: Int64 = 0
    // CANDIDATE staging for a re-declaration: the bounds AND size in force before
    // the in-flight candidate first touched this instance. A rejected attempt
    // restores them, so a candidate that is never accepted cannot leave its
    // declaration or the geometry it solved with behind in an object the accepted
    // scene is still using.
    private var boundsRollbackArmedValue: Bool = false
    private var boundsRollbackFirstMinimumValue: Int64 = 0
    private var boundsRollbackSecondMinimumValue: Int64 = 0
    private var boundsRollbackFirstSizeValue: Int64 = 0
    private var firstSizeValue: Int64
    private var firstMinimumValue: Int64
    private var secondMinimumValue: Int64
    /// The track (handle included) the ACCEPTED scene really solved. Zero until
    /// a layout was accepted, so no sample width is ever invented here.
    private var acceptedTrackValue: Int64 = 0
    private var acceptedHandleValue: Int64 = 1
    private var acceptedFirstSizeValue: Int64 = 0
    // A drag is a sequence of writes to this view-state owner. Its own accepted
    // redraw must preserve capture, while another size/bounds writer must not
    // be overwritten by a stale pointer update (including a same-value write).
    private var captureRevisionValue: Int64 = 0

    public init(firstSize: Int64, firstMinimum: Int64, secondMinimum: Int64) {
        this.firstSizeValue = if (firstSize > 0) {
            firstSize
        } else {
            0
        }
        this.firstMinimumValue = if (firstMinimum > 0) {
            firstMinimum
        } else {
            0
        }
        this.secondMinimumValue = if (secondMinimum > 0) {
            secondMinimum
        } else {
            0
        }
    }

    /// Claims this split state for one window instance; see
    /// `CjguiComposableUiScrollViewport.claimOwner`.
    public func claimOwner(windowToken: Int64): Bool {
        if (windowToken <= 0) {
            return false
        }
        if (ownerWindowTokenValue == 0) {
            ownerWindowTokenValue = windowToken
            return true
        }
        return ownerWindowTokenValue == windowToken
    }
    public func ownerWindowToken(): Int64 {
        return ownerWindowTokenValue
    }
    public func firstSize(): Int64 {
        return firstSizeValue
    }
    public func firstMinimum(): Int64 {
        return firstMinimumValue
    }
    public func secondMinimum(): Int64 {
        return secondMinimumValue
    }

    /// Consumes a NEW declaration of the two minimums for an instance that already
    /// exists. The person's current size is untouched: the next solve clamps it
    /// with the ONE size rule against the real track and the new minimums, so a
    /// legal re-declaration of the constraints is honoured instead of silently
    /// keeping the old bounds.
    ///
    /// Both values are EXPLICIT declarations: `0` is a legal minimum ("no bound"),
    /// not "undeclared". A declaration absent from the description is expressed by
    /// NOT calling this at all, so removing a property can fall back to the public
    /// default instead of silently keeping an older value, and a read-only size
    /// query can never rewrite the constraints.
    public func declareBounds(firstMinimum: Int64, secondMinimum: Int64): Unit {
        let nextFirst = if (firstMinimum > 0) {
            firstMinimum
        } else {
            0
        }
        let nextSecond = if (secondMinimum > 0) {
            secondMinimum
        } else {
            0
        }
        if (nextFirst != firstMinimumValue || nextSecond != secondMinimumValue) {
            advanceCaptureRevision()
        }
        firstMinimumValue = nextFirst
        secondMinimumValue = nextSecond
    }

    /// Candidate counterpart of `declareBounds`: applies the new declaration for
    /// THIS build while remembering the values in force before the candidate first
    /// touched this instance. `commitStagedBoundsDeclaration` keeps the new
    /// values; `discardStagedBoundsDeclaration` puts the old ones back, so a
    /// rejected candidate cannot rewrite the bounds an accepted split is using.
    public func stageBoundsDeclaration(firstMinimum: Int64, secondMinimum: Int64): Unit {
        if (!boundsRollbackArmedValue) {
            boundsRollbackArmedValue = true
            boundsRollbackFirstMinimumValue = firstMinimumValue
            boundsRollbackSecondMinimumValue = secondMinimumValue
            boundsRollbackFirstSizeValue = firstSizeValue
        }
        // This is only a candidate. Revision advances at acceptance, never at
        // staging, so rejection restores the old capture capability exactly.
        firstMinimumValue = if (firstMinimum > 0) { firstMinimum } else { 0 }
        secondMinimumValue = if (secondMinimum > 0) { secondMinimum } else { 0 }
    }

    /// Publishes the staged declaration together with the accepted scene.
    public func commitStagedBoundsDeclaration(): Unit {
        if (boundsRollbackArmedValue &&
            (firstMinimumValue != boundsRollbackFirstMinimumValue ||
             secondMinimumValue != boundsRollbackSecondMinimumValue ||
             firstSizeValue != boundsRollbackFirstSizeValue)) {
            advanceCaptureRevision()
        }
        boundsRollbackArmedValue = false
    }

    /// Gives the pre-candidate bounds and size back when the attempt is rejected.
    /// The size is included because the candidate's own solve writes the size it
    /// clamped against the candidate bounds; a rejected attempt must leave the
    /// accepted instance's own size as the person left it.
    public func discardStagedBoundsDeclaration(): Unit {
        if (boundsRollbackArmedValue) {
            firstMinimumValue = boundsRollbackFirstMinimumValue
            secondMinimumValue = boundsRollbackSecondMinimumValue
            firstSizeValue = boundsRollbackFirstSizeValue
            boundsRollbackArmedValue = false
        }
    }

    /// True while a candidate declaration is applied but not yet accepted.
    public func hasStagedBoundsDeclaration(): Bool {
        return boundsRollbackArmedValue
    }

    /// Releases this instance for the window that owned it. Only the owning window
    /// token may release, so a rejected or foreign window can never drop another
    /// window's rights.
    public func releaseOwner(windowToken: Int64): Bool {
        if (windowToken <= 0 || ownerWindowTokenValue != windowToken) {
            return false
        }
        ownerWindowTokenValue = 0
        return true
    }

    /// Lifetime identity; see `viewStateIdentityValue`.
    public func viewStateIdentity(): Int64 {
        return viewStateIdentityValue
    }

    public func captureRevision(): Int64 { return captureRevisionValue }

    private func advanceCaptureRevision(): Unit {
        if (captureRevisionValue == Int64.Max) {
            throw IllegalStateException("split capture revision exhausted")
        }
        captureRevisionValue += 1
    }

    /// Framework bookkeeping for one accepted-structure walk.
    func markLive(stamp: Int64): Unit {
        liveStampValue = stamp
    }

    func liveStamp(): Int64 {
        return liveStampValue
    }

    /// The ONE size rule shared by the divider drag, the keyboard and the layout:
    /// `CjguiComposableUiSplitGeometry.firstSizeForTrack` already bounds the
    /// requested size by BOTH declared minimums and by the track that is really
    /// available, so the value recorded here is exactly the value the layout
    /// solves. Keeping a second, subtly different rule here made the state record
    /// a size the accepted geometry never used (and then poisoned the drag origin
    /// derived from it).
    public func applyFirstSize(requested: Int64, track: Int64, handleSize: Int64): Int64 {
        let bounded = CjguiComposableUiSplitGeometry.firstSizeForTrack(requested, track, handleSize, firstMinimumValue,
            secondMinimumValue)
        firstSizeValue = bounded
        advanceCaptureRevision()
        return bounded
    }

    /// The window's captured gesture may advance only its own revision. A
    /// separately accepted write is a conflict even if it chose the same size.
    public func applyCapturedFirstSize(expectedRevision: Int64, requested: Int64, track: Int64,
        handleSize: Int64): ?Int64 {
        if (expectedRevision != captureRevisionValue || ownerWindowTokenValue == 0) { return None }
        let _ = applyFirstSize(requested, track, handleSize)
        return Some(captureRevisionValue)
    }

    /// The track and handle thickness of the ACCEPTED scene. Candidate solves
    /// only stage these facts, so a rejected attempt can never move the bounds a
    /// real drag is clamped against.
    public func acceptSplitTrack(track: Int64, handleSize: Int64, firstSize: Int64): Unit {
        acceptedTrackValue = if (track > 0) {
            track
        } else {
            0
        }
        acceptedHandleValue = if (handleSize > 0) {
            handleSize
        } else {
            1
        }
        acceptedFirstSizeValue = if (firstSize > 0) {
            firstSize
        } else {
            0
        }
    }
    public func acceptedTrack(): Int64 {
        return acceptedTrackValue
    }
    public func acceptedHandleSize(): Int64 {
        return acceptedHandleValue
    }
    /// The first pane width the ACCEPTED scene really allocated. Zero until a
    /// layout was accepted, so geometry derived from it can never use a request.
    public func acceptedFirstSize(): Int64 {
        return acceptedFirstSizeValue
    }

    /// Applies the framework's ONE size rule to a requested size. Before any
    /// layout was accepted the track is unknown, so only the declared minimums
    /// bound the value instead of an invented sample track.
    public func applyAcceptedFirstSize(requested: Int64): Int64 {
        if (acceptedTrackValue <= 0) {
            var bounded = if (requested < firstMinimumValue) {
                firstMinimumValue
            } else {
                requested
            }
            if (bounded < 0) {
                bounded = 0
            }
            firstSizeValue = bounded
            return bounded
        }
        return applyFirstSize(requested, acceptedTrackValue, acceptedHandleValue)
    }

    /// Stores an already-bounded size, such as the layout's own clamp result.
    public func setFirstSize(size: Int64): Unit {
        firstSizeValue = if (size > 0) {
            size
        } else {
            0
        }
        advanceCaptureRevision()
    }
}

/// One CANDIDATE split fact of a solve: the instance's view state plus the track
/// the solver really used. The window promotes it with the scene it accepts and
/// discards it with a rejected candidate, so a trial layout never publishes.
public class CjguiComposableUiSplitTrackFact {
    public let state: CjguiComposableUiSplitState
    public let track: Int64
    public let handleSize: Int64
    /// The first pane's width this solve really allocated. The window promotes it
    /// with the same scene, so a drag origin (or a keyboard base) can use the
    /// ACCEPTED geometry instead of a request that may never have been solved.
    public let firstSize: Int64
    public init(state: CjguiComposableUiSplitState, track: Int64, handleSize: Int64, firstSize: Int64) {
        this.state = state
        this.track = track
        this.handleSize = handleSize
        this.firstSize = firstSize
    }
}

/// Cangjie-owned view state for ONE tab container instance: which page is
/// ACTIVE. Selecting a page is a WINDOW view fact, never a business write: the
/// declaration's initial page only seeds a NEW instance, so re-submitting the
/// same structure (a reorder, a style change or an ordinary field refresh) can
/// never silently move a person back to the declared page.
///
/// Stability: experimental. This is the minimal public seam for generated and
/// handwritten tab containers; the shape may change, and it never carries a
/// business value.
public class CjguiComposableUiTabsState {
    // Per-window view state: see CjguiComposableUiScrollViewport.claimOwner.
    private var ownerWindowTokenValue: Int64 = 0
    // Lifetime identity / accepted-structure stamp; see
    // CjguiComposableUiSplitState.
    private let viewStateIdentityValue: Int64 = CjguiComposableUiViewStateAllocator.allocate()
    private var liveStampValue: Int64 = 0
    private var activeKeyValue: String = ""
    /// The page the DECLARATION asked for when this instance was created. It is
    /// kept separate from the active page so a later legal re-declaration that
    /// changes only the initial page cannot override a person's selection.
    private var declaredKeyValue: String = ""
    // CANDIDATE reconcile staging. A candidate build may drop the active page,
    // which must move the CANDIDATE scene to the fallback page; the live value
    // (a person's selection, or the last accepted page) is published only when
    // the scene containing it is accepted. A rejected candidate therefore cannot
    // move an accepted container, and a newer legal selection made while the
    // candidate was in flight is never overwritten by an older staging pass.
    private var stagedReconcileActiveValue: Bool = false
    private var stagedActiveKeyValue: String = ""
    private var stagedDeclaredKeyValue: String = ""
    private var stagedAvailableKeysValue: ArrayList<String> = ArrayList<String>()

    public init(initialPage: String) {
        this.activeKeyValue = initialPage
        this.declaredKeyValue = initialPage
    }

    /// The page this instance currently shows. Empty only before the first
    /// declaration seeded it.
    /// Claims this tab state for one window instance; see
    /// `CjguiComposableUiScrollViewport.claimOwner`.
    public func claimOwner(windowToken: Int64): Bool {
        if (windowToken <= 0) {
            return false
        }
        if (ownerWindowTokenValue == 0) {
            ownerWindowTokenValue = windowToken
            return true
        }
        return ownerWindowTokenValue == windowToken
    }
    public func ownerWindowToken(): Int64 {
        return ownerWindowTokenValue
    }

    /// Releases this instance for the window that owned it. Only the owning
    /// window token may release.
    public func releaseOwner(windowToken: Int64): Bool {
        if (windowToken <= 0 || ownerWindowTokenValue != windowToken) {
            return false
        }
        ownerWindowTokenValue = 0
        return true
    }

    /// Lifetime identity; see `viewStateIdentityValue`.
    public func viewStateIdentity(): Int64 {
        return viewStateIdentityValue
    }

    /// Framework bookkeeping for one accepted-structure walk.
    func markLive(stamp: Int64): Unit {
        liveStampValue = stamp
    }

    func liveStamp(): Int64 {
        return liveStampValue
    }

    /// The page this instance currently shows. While a candidate reconcile is
    /// staged, this is the page the CANDIDATE scene uses; the accepted value is
    /// restored/discarded at the same transaction boundary.
    public func activeKey(): String {
        return if (stagedReconcileActiveValue) {
            stagedActiveKeyValue
        } else {
            activeKeyValue
        }
    }

    public func declaredKey(): String {
        return if (stagedReconcileActiveValue) {
            stagedDeclaredKeyValue
        } else {
            declaredKeyValue
        }
    }

    /// True while a candidate reconcile is applied but not yet accepted.
    public func hasStagedReconcile(): Bool {
        return stagedReconcileActiveValue
    }

    /// Selects a page for the next accepted scene. Returns true when the
    /// selection moved, so a caller only requests a projection when something
    /// really changed.
    public func select(key: String): Bool {
        if (key.size == 0 || key == activeKeyValue) {
            return false
        }
        activeKeyValue = key
        return true
    }

    /// Keeps a page the instance already shows, or adopts the declared one when
    /// the current selection is no longer part of the description (a removed
    /// page must not leave the container pointing at nothing). Returns true when
    /// the active page changed.
    public func reconcile(availableKeys: ArrayList<String>, declaredKey: String): Bool {
        declaredKeyValue = declaredKey
        for (key in availableKeys) {
            if (key == activeKeyValue) {
                return false
            }
        }
        let fallback = if (declaredKey.size > 0) {
            declaredKey
        } else if (availableKeys.size > 0) {
            availableKeys[0]
        } else {
            ""
        }
        if (fallback == activeKeyValue) {
            return false
        }
        activeKeyValue = fallback
        return true
    }

    /// Candidate counterpart of `reconcile`: computes the page the candidate
    /// scene must show and remembers it without publishing it. Returns true when
    /// the candidate's active page differs from the accepted one.
    public func stageReconcile(availableKeys: ArrayList<String>, declaredKey: String): Bool {
        stagedReconcileActiveValue = true
        stagedDeclaredKeyValue = declaredKey
        stagedAvailableKeysValue = ArrayList<String>(availableKeys)
        var effective = activeKeyValue
        var found = false
        for (key in availableKeys) {
            if (key == activeKeyValue) {
                found = true
            }
        }
        if (!found) {
            effective = if (declaredKey.size > 0) {
                declaredKey
            } else if (availableKeys.size > 0) {
                availableKeys[0]
            } else {
                ""
            }
        }
        stagedActiveKeyValue = effective
        return effective != activeKeyValue
    }

    /// Publishes the staged reconcile with the accepted scene. A page the person
    /// selected while the candidate was in flight and that is still part of the
    /// accepted description wins over the older staging pass; otherwise the
    /// staged fallback is adopted so a removed page cannot leave the container
    /// pointing at nothing.
    public func commitStagedReconcile(): Unit {
        if (!stagedReconcileActiveValue) {
            return
        }
        declaredKeyValue = stagedDeclaredKeyValue
        var liveStillAvailable = false
        for (key in stagedAvailableKeysValue) {
            if (key == activeKeyValue) {
                liveStillAvailable = true
            }
        }
        if (!liveStillAvailable) {
            activeKeyValue = stagedActiveKeyValue
        }
        stagedReconcileActiveValue = false
        stagedAvailableKeysValue = ArrayList<String>()
    }

    /// Drops the staged reconcile of a rejected/abandoned attempt. The accepted
    /// active page and the person's pending selection are untouched.
    public func discardStagedReconcile(): Unit {
        stagedReconcileActiveValue = false
        stagedAvailableKeysValue = ArrayList<String>()
    }
}
