package cjgui

import std.env.*

enum CjguiWindowProxyRecoveryAttempt {
    | Wait
    | Refresh
    | Restore(Bool, Bool, Bool)
}

struct CjguiWindowProxyRecoveryCalibration {
    let session: ?CjguiTextSession
    let receiptEpoch: Int64
    let receiptMirror: Int64
    let sourceVersion: Int64
    let mirrorText: String
    let refreshProjection: Bool

    init(session!: ?CjguiTextSession = None, receiptEpoch!: Int64 = -1, receiptMirror!: Int64 = -1,
        sourceVersion!: Int64 = -1, mirrorText!: String = "", refreshProjection!: Bool = false) {
        this.session = session
        this.receiptEpoch = receiptEpoch
        this.receiptMirror = receiptMirror
        this.sourceVersion = sourceVersion
        this.mirrorText = mirrorText
        this.refreshProjection = refreshProjection
    }
}

/// Holds the one pending rollback after a platform proxy has applied a refused
/// edit. Supply actual scene and focus facts again after any layout refresh.
/// Only the window can publish accepted focus and finish an installed range.
class CjguiWindowProxyRecovery {
    private var pending = false
    private var nodeId: Int64 = -1
    private var resourceId: Int64 = -1
    private var nodeKind: Int64 = -1
    private var requestBindingEpoch = 0u64
    private var attempts: Int64 = 0
    private var recoveries: Int64 = 0
    private var failures: Int64 = 0
    private let traceEnabled = getVariable("CJGUI_RESTORE_REQUEST_TRACE") == Some("1")
    private var traceCount: Int64 = 0

    func schedule(nodeId: Int64, resourceId: Int64, nodeKind: Int64, bindingEpoch: UInt64): Unit {
        pending = true
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        requestBindingEpoch = bindingEpoch
        attempts = 0
    }

    func isPending(): Bool { return pending }
    func recoveryCount(): Int64 { return recoveries }
    func failureCount(): Int64 { return failures }
    func attemptCount(): Int64 { return attempts }
    func bindingEpoch(): UInt64 { return requestBindingEpoch }
    func targetIdentity(): (Int64, Int64, Int64) { return (nodeId, resourceId, nodeKind) }

    func targets(node: CjguiComposableUiLayoutNode): Bool {
        return pending && matchesTarget(node.nodeId, node.resourceId, node.nodeKind)
    }

    private func matchesTarget(node: Int64, resource: Int64, kind: Int64): Bool {
        return nodeId == node && resourceId == resource && nodeKind == kind
    }

    func beginTrace(): Bool {
        if (!traceEnabled || traceCount >= 64) { return false }
        traceCount += 1
        return true
    }

    func beginAttempt(isWindowOpen: Bool, bindingEpoch: UInt64, session: ?CjguiTextSession,
        source: (Int64, Int64, Int64), presentation: (Int64, Int64), presentPending: Bool,
        ownerIsCurrent: () -> Bool, trace: (String) -> Unit, recordRestoreFailure: () -> Unit):
        CjguiWindowProxyRecoveryAttempt {
        if (!pending || !isWindowOpen) {
            return CjguiWindowProxyRecoveryAttempt.Wait
        }
        if (requestBindingEpoch != bindingEpoch) {
            trace("binding_superseded")
            pending = false
            return CjguiWindowProxyRecoveryAttempt.Wait
        }
        let visual = nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            nodeId == presentation[0] && resourceId == presentation[1]
        let owned = if (let Some(value) <- session) {
            value.boundNode() == nodeId && matchesTarget(source[0], source[1], source[2])
        } else {
            false
        }
        let singleLine = owned && (nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
            nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT)
        if (!visual && (!owned || singleLine)) {
            // Waiting on an accepted owner scene does not spend a restore attempt.
            if (presentPending) {
                trace("wait_pending_present")
                return CjguiWindowProxyRecoveryAttempt.Wait
            }
            if (!ownerIsCurrent()) {
                return CjguiWindowProxyRecoveryAttempt.Refresh
            }
        }
        if (attempts >= 3) {
            // Keep the input lock and report exhaustion only once.
            if (attempts == 3) {
                trace("attempts_exhausted")
                failures += 1
                recordRestoreFailure()
                attempts += 1
            }
            return CjguiWindowProxyRecoveryAttempt.Wait
        }
        attempts += 1
        trace("attempt")
        return CjguiWindowProxyRecoveryAttempt.Restore(visual, owned, singleLine)
    }

    func calibrate(session: ?CjguiTextSession, visual: Bool, owned: Bool, singleLine: Bool):
        ?CjguiWindowProxyRecoveryCalibration {
        let value = match (session) {
            case Some(current) => current
            case None => return Some(CjguiWindowProxyRecoveryCalibration())
        }
        if ((!visual && !owned) || !value.awaitingCalibration()) {
            return Some(CjguiWindowProxyRecoveryCalibration())
        }
        if (!value.recalibrate()) { return None }
        let receipt = value.restorationReceipt()
        if (visual) {
            // A fragment uses its own accepted body and coordinates. The
            // recalibrated mirror still supplies the receipt that unlocks input.
            return if (receipt[0] < 0) { None } else {
                Some(CjguiWindowProxyRecoveryCalibration(session: Some(value), receiptEpoch: receipt[0],
                    receiptMirror: receipt[1], refreshProjection: true))
            }
        }
        let snapshot = value.mirrorSnapshot()
        if (receipt[0] < 0 || !snapshot.prepared) { return None }
        return Some(CjguiWindowProxyRecoveryCalibration(session: Some(value), receiptEpoch: receipt[0],
            receiptMirror: receipt[1], sourceVersion: snapshot.contentVersion, mirrorText: snapshot.text,
            refreshProjection: !singleLine))
    }

    func resolveTarget(scene: CjguiComposableUiScene, visual: Bool): ?CjguiComposableUiLayoutNode {
        let target = if (visual) {
            scene.resolvePointerTarget(nodeId, resourceId, nodeKind, scene.version)
        } else {
            scene.resolveInput(nodeId, resourceId, nodeKind, scene.version)
        }
        return if (matchesTarget(target.nodeId, target.resourceId, target.nodeKind)) { Some(target) } else { None }
    }

    func selectionFor(visual: Bool, owned: Bool, restoredSession: ?CjguiTextSession,
        currentSession: ?CjguiTextSession, boundSourceNode: Int64, focusedStart: Int64, focusedEnd: Int64):
        (Int64, Int64) {
        if (!visual && owned) {
            // Source selection is measured against its mirror. The focus
            // shadow may refer to an older body or to a visual fragment.
            let authority = if (restoredSession.isSome()) { restoredSession } else { currentSession }
            if (let Some(session) <- authority) {
                if (session.boundNode() == boundSourceNode && session.selectionCoordinatesMatchMirror()) {
                    let selected = session.selection16()
                    return (selected[0], selected[1])
                }
            }
        }
        return (focusedStart, focusedEnd)
    }

    func restoreProxy(body: String, visual: Bool, restoreStart: Int64, restoreEnd: Int64, acceptedUnits: Int64,
        renderer: () -> (UInt64, Int64), focusedSelection: () -> (Int64, Int64)): (Bool, Int64, Int64) {
        let (session, _) = renderer()
        let outcome = internalRendererRecoverActiveTextProxy(session, nodeId, resourceId, nodeKind, body)
        var selectedStatus = outcome[0]
        var selectedStart = outcome[1]
        var selectedEnd = outcome[2]
        if (outcome[0] == CJGUI_INTERNAL_RENDERER_OK) {
            let (updatedSession, version) = renderer()
            let restored = internalRendererRestoreComposableSelection(updatedSession,
                nodeId, resourceId, nodeKind, version, body, restoreStart, restoreEnd)
            selectedStatus = restored[0]
            selectedStart = restored[1]
            selectedEnd = restored[2]
        }
        let (_, version) = renderer()
        let (focusedStart, focusedEnd) = focusedSelection()
        getStdOut().writeln("CJGUI_VISUAL_RECOVERY target=${nodeId} " +
            "visual=${visual} scene=${version} before_selection=${focusedStart}:${focusedEnd} " +
            "requested_selection=${restoreStart}:${restoreEnd} accepted_units=${acceptedUnits} " +
            "recover_status=${outcome[0]} selection_status=${selectedStatus} " +
            "after_selection=${selectedStart}:${selectedEnd}")
        return (outcome[0] == CJGUI_INTERNAL_RENDERER_OK && selectedStatus == CJGUI_INTERNAL_RENDERER_OK,
            selectedStart, selectedEnd)
    }

    func complete(): Unit {
        pending = false
        recoveries += 1
    }

    func retireUnlessFocused(focusedNode: Int64, focusedResource: Int64, focusedKind: Int64): Unit {
        if (!matchesTarget(focusedNode, focusedResource, focusedKind)) { pending = false }
    }
}
