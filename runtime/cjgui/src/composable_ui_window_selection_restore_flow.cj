package cjgui

import std.collection.*
import std.env.*

func cjguiSelectionCommandsToRepublish(commandState: CjguiWindowCommandState,
    targetBindingEpoch: UInt64): ?ArrayList<CjguiComposableUiCommand> {
    var stale = false
    let declarations = ArrayList<CjguiComposableUiCommand>()
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        declarations.add(binding.declaration)
        if (binding.identity.isNone() ||
            binding.identity.getOrThrow().textSessionBindingEpoch != targetBindingEpoch) {
            stale = true
        }
    }
    return if (stale) { Some(declarations) } else { None }
}

func cjguiInitialTextFocusSession(ticket: CjguiTextSelectionTicket,
    session: ?CjguiTextSession): ?CjguiTextSession {
    let bound = match (session) {
        case Some(value) => value
        case None => return None
    }
    let _ = bound.refreshMirror()
    if (!bound.isBound() || !bound.selectionTicketMatches(ticket)) {
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
            let current = bound.freezeSelectionTicket()
            println("CJGUI_FIRST_FOCUS_TICKET phase=retired context=${ticket.contextEpoch}:${current.contextEpoch} " +
                "mirror=${ticket.mirrorRevision}:${current.mirrorRevision} " +
                "content=${ticket.contentVersion}:${current.contentVersion} " +
                "source=${ticket.sourceVersion}:${current.sourceVersion} " +
                "selection=${ticket.selectionRevision}:${current.selectionRevision}")
        }
        return None
    }
    return Some(bound)
}

/// The accepted node must still be the owned text surface with this mirror.
func cjguiInitialTextFocusNodeEligible(scene: CjguiComposableUiScene, session: CjguiTextSession,
    ownedNodeId: Int64, ownedResourceId: Int64, ownedNodeKind: Int64): Bool {
    let node = scene.nodeForId(ownedNodeId)
    if (node.nodeId != ownedNodeId || node.resourceId != ownedResourceId ||
        node.nodeKind != ownedNodeKind || node.value != session.mirrorText() ||
        !session.selectionCoordinatesMatchMirror()) { return false }
    return true
}

/// Record the installed owner receipt using the turn and scene that accepted it.
func cjguiTraceSelectionOwnerReturn(turn: UInt64, sessionToken: UInt64, completed: CjguiInstalledSelectionCompletion,
    selected: CjguiSourceSelectionSnapshot): Unit {
    let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
        UInt64(selected.version), completed.rendererSessionGeneration, 465u32, UInt64(completed.targetSceneVersion))
    let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
        UInt64(selected.anchorByte), completed.rendererSessionGeneration, 466u32, UInt64(completed.targetSceneVersion))
    let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
        UInt64(selected.focusByte), completed.rendererSessionGeneration, 467u32, UInt64(completed.targetSceneVersion))
}

func cjguiTraceInstalledSelectionReceipt(completed: CjguiInstalledSelectionCompletion,
    selected: CjguiSourceSelectionSnapshot): Unit {
    if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
        getStdOut().writeln("CJGUI_SELECTION_OWNER_RECEIPT mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
            "session=${completed.windowSession} renderer_session=${completed.rendererSessionGeneration} window_instance=${completed.windowInstanceToken} " +
            "transfer=${completed.transferId} session_epoch=${selected.sessionEpoch} owner_version=${selected.version} owner_revision=${selected.revision} " +
            "source_anchor=${selected.anchorByte} source_focus=${selected.focusByte} context_epoch=${completed.sourceContextEpoch} " +
            "scene=${completed.targetSceneVersion} projection=${completed.targetProjectionVersion} binding=${completed.targetBindingEpoch} " +
            "node=${completed.targetNodeId} resource=${completed.targetResourceId} kind=${completed.targetNodeKind} " +
            "proxy_generation=${completed.targetProxyGeneration} native_selection_revision=${completed.targetSelectionRevision} " +
            "proxy_start16=${completed.targetSelectionStart16} proxy_end16=${completed.targetSelectionEnd16}")
    }
}


/// The one-time opening choice remains separate from the concrete restore
/// request until the owner ticket and an eligible accepted scene agree.
class CjguiWindowInitialTextFocus {
    private var issued = false
    private var ticket: ?CjguiTextSelectionTicket = None
    private var requestId: Int64 = -1
    private var fixtureWindowState: ?(Bool, Bool, Bool, Bool, Bool) = None

    func hasIssued(): Bool { return issued }
    func hasIntent(): Bool { return ticket.isSome() }
    func canQueue(): Bool { return ticket.isSome() && requestId < 0 }

    func retain(session: CjguiTextSession): CjguiTextSelectionTicket {
        // Reading the source can reenter. Reserve the one-time intent first.
        issued = true
        let frozen = session.freezeSelectionTicket()
        ticket = Some(frozen)
        requestId = -1
        return frozen
    }

    func sessionForIntent(owned: ?CjguiTextSession): ?CjguiTextSession {
        return cjguiInitialTextFocusSession(ticket.getOrThrow(), owned)
    }

    func ownsRequest(id: Int64): Bool { return requestId == id }
    func recordQueuedRequest(id: Int64): Unit { requestId = id }

    func clear(): Unit {
        ticket = None
        requestId = -1
    }

    func fixtureEligibility(): ?Bool {
        if (let Some(state) <- fixtureWindowState) {
            return Some(state[0] && state[1] && state[2] && state[3] && !state[4])
        }
        return None
    }

    func setFixtureWindowState(state: (Bool, Bool, Bool, Bool, Bool)): Unit {
        fixtureWindowState = Some(state)
    }

    func requestInitialOwnedTextFocusRestore(textBinding: CjguiWindowTextBinding): Bool {
        if (this.hasIssued()) { return this.hasIntent() }
        let session = match (textBinding.session) { case Some(s) => s; case None => return false }
        if (!session.isBound()) { return false }
        let ticket = this.retain(session)
        getStdOut().writeln("CJGUI_FIRST_FOCUS_INTENT phase=retained before_scene=true")
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
            println("CJGUI_FIRST_FOCUS_TICKET phase=frozen context=${ticket.contextEpoch} mirror=${ticket.mirrorRevision} " +
                "content=${ticket.contentVersion} source=${ticket.sourceVersion} selection=${ticket.selectionRevision}")
        }
        getStdOut().flush()
        return true
    }
}

func cjguiDrainSourceInstallRecoveryLog(nativeLifetime: CjguiWindowNativeLifetime, controller: CjguiComposableUiController): Int64 {
    if (!internalRendererWindowsSourceSettlementSupported()) { return 0 }
    let receiver = match (controller as CjguiComposableUiSourceRecoveryProvider) {
        case Some(value) => value
        case None => return 0
    }
    var accepted: Int64 = 0
    while (accepted < 64) {
        let (status, pending) = internalRendererPeekSourceInstallRecovery(nativeLifetime.sessionToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK || pending.isNone()) { break }
        let record = pending.getOrThrow()
        try {
            if (!receiver.receiveSourceInstallRecovery(record)) { break }
        } catch (error: Exception) { break }
        if (internalRendererAckSourceInstallRecovery(nativeLifetime.sessionToken, record.recordId) !=
            CJGUI_INTERNAL_RENDERER_OK) { break }
        accepted += 1
    }
    return accepted
}
