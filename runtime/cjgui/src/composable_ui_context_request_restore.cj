// Wave 14B U3.2/U3.3 framework handoff.
//
// Two independently trackable values live here, outside the window host file:
//
// 1. `CjguiContextTextHitTicket` records the guarded ticket that an accepted
//    OFF-CARET text hit adopts after the consumer maps the pointer against its
//    accepted source map and installs the hit selection. Admission is a pure
//    function of the request identity, the accepted scene node, the bound text
//    session and the binding epoch; nothing here reads the window.
// 2. `CjguiContextRestoreIntent` is the one-shot, versioned handoff for a
//    restored context command (the right-click `撤销` / `重做` rows). It crosses
//    the accepted menu dismissal and the selection/focus installation, then
//    admits exactly one canonical history invocation. CjguiContextRestoreIntentState.Stale, unavailable and
//    duplicate outcomes are named; none of them is silently swallowed.
package cjgui

/// Why an off-caret text hit was or was not admitted into the context request.
public enum CjguiContextTextHitOutcome {
    | Adopted
    | TicketAlreadyPresent
    | NotPointerOrigin
    | NotTextTarget
    | SceneRegressed
    | TargetChanged
    | TargetUnavailable
    | NoTextSession
    | SessionRebound
    | BindingChanged
    | DocumentChanged
    | SelectionUnavailable
}

public func cjguiContextTextHitOutcomeCode(outcome: CjguiContextTextHitOutcome): String {
    return match (outcome) {
        case CjguiContextTextHitOutcome.Adopted => "adopted"
        case CjguiContextTextHitOutcome.TicketAlreadyPresent => "ticket_already_present"
        case CjguiContextTextHitOutcome.NotPointerOrigin => "not_pointer_origin"
        case CjguiContextTextHitOutcome.NotTextTarget => "not_text_target"
        case CjguiContextTextHitOutcome.SceneRegressed => "scene_regressed"
        case CjguiContextTextHitOutcome.TargetChanged => "target_changed"
        case CjguiContextTextHitOutcome.TargetUnavailable => "target_unavailable"
        case CjguiContextTextHitOutcome.NoTextSession => "no_text_session"
        case CjguiContextTextHitOutcome.SessionRebound => "session_rebound"
        case CjguiContextTextHitOutcome.BindingChanged => "binding_changed"
        case CjguiContextTextHitOutcome.DocumentChanged => "document_changed"
        case CjguiContextTextHitOutcome.SelectionUnavailable => "selection_unavailable"
    }
}

/// The guarded result of one accepted off-caret hit. It names exactly which
/// scene version, document context epoch, binding epoch and source selection
/// the request now owns. The window keeps the live ticket; consumers only read
/// this value for evidence. Constructing one does not grant selection or edit
/// authority.
public class CjguiContextTextHitTicket {
    public let requestId: Int64
    public let sceneVersion: Int64
    public let bindingEpoch: UInt64
    public let contextEpoch: Int64
    public let ticket: CjguiTextSelectionTicket
    public let anchor16: Int64
    public let focus16: Int64
    public let proxyStart16: Int64
    public let proxyEnd16: Int64
    public let nodeId: Int64
    public let resourceId: Int64
    public let nodeKind: Int64
    public let identityKey: String
    public let value: String

    init(requestId: Int64, sceneVersion: Int64, bindingEpoch: UInt64, contextEpoch: Int64,
        ticket: CjguiTextSelectionTicket, anchor16: Int64, focus16: Int64,
        proxyStart16: Int64, proxyEnd16: Int64, nodeId: Int64, resourceId: Int64,
        nodeKind: Int64, identityKey: String, value: String) {
        this.requestId = requestId
        this.sceneVersion = sceneVersion
        this.bindingEpoch = bindingEpoch
        this.contextEpoch = contextEpoch
        this.ticket = ticket
        this.anchor16 = anchor16
        this.focus16 = focus16
        this.proxyStart16 = proxyStart16
        this.proxyEnd16 = proxyEnd16
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.identityKey = identityKey
        this.value = value
    }
}

public class CjguiContextTextHitAdoption {
    public let outcome: CjguiContextTextHitOutcome
    public let ticket: ?CjguiContextTextHitTicket

    init(outcome: CjguiContextTextHitOutcome, ticket: ?CjguiContextTextHitTicket) {
        this.outcome = outcome
        this.ticket = ticket
    }

    public func adopted(): Bool {
        return match (outcome) {
            case CjguiContextTextHitOutcome.Adopted => true
            case _ => false
        }
    }

    public func reasonCode(): String { return cjguiContextTextHitOutcomeCode(outcome) }
}

private func cjguiContextTextHitRefusal(outcome: CjguiContextTextHitOutcome): CjguiContextTextHitAdoption {
    return CjguiContextTextHitAdoption(outcome, None)
}

/// Admit one off-caret pointer hit against the accepted scene and the live
/// text session. `requestSession` and `requestContextEpoch` are the session
/// object and context epoch frozen when the request was published; a rebind,
/// unbind, rebind-to-another-document or presentation rebind changes either
/// the object or the epoch and is refused by name. `acceptedNode` is the
/// current accepted node resolved for the request's node id; every identity
/// field must still match. `proxyStart16` / `proxyEnd16` are the native
/// presentation selection read for that node, or -1 when unavailable.
func cjguiAdoptContextTextHitTicket(origin: String, requestId: Int64,
    requestSceneVersion: Int64, acceptedSceneVersion: Int64, requestBindingEpoch: UInt64,
    requestContextEpoch: Int64, requestNodeId: Int64, requestResourceId: Int64,
    requestNodeKind: Int64, requestIdentityKey: String, requestValue: String,
    acceptedNode: CjguiComposableUiLayoutNode, requestSession: ?CjguiTextSession,
    boundSession: ?CjguiTextSession, currentBindingEpoch: UInt64,
    proxyStart16: Int64, proxyEnd16: Int64,
    expectedSelection!: ?CjguiTextSelectionTicket = None): CjguiContextTextHitAdoption {
    // A keyboard-invoked menu keeps using keyboard focus; only the captured
    // pointer path may adopt a hit against another fragment.
    if (origin != "pointer") { return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.NotPointerOrigin) }
    if (requestNodeKind != CJGUI_COMPOSABLE_UI_TEXT) {
        return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.NotTextTarget)
    }
    if (acceptedSceneVersion < requestSceneVersion) {
        return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.SceneRegressed)
    }
    if (acceptedNode.nodeId != requestNodeId || acceptedNode.resourceId != requestResourceId ||
        acceptedNode.nodeKind != requestNodeKind || acceptedNode.identityKey != requestIdentityKey ||
        acceptedNode.value != requestValue) {
        return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.TargetChanged)
    }
    if (!acceptedNode.isEnabled) { return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.TargetUnavailable) }
    let session = match (boundSession) {
        case Some(value) => value
        case None => return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.NoTextSession)
    }
    let expected = match (requestSession) {
        case Some(value) => value
        case None => return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.SessionRebound)
    }
    // Document/owner identity: the binding must still own the exact session
    // object captured at request publication and that object must still be
    // bound. A same-node rebind creates a new session object and is refused.
    if (!refEq(session, expected)) { return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.SessionRebound) }
    if (!session.isBound()) { return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.NoTextSession) }
    if (currentBindingEpoch != requestBindingEpoch) {
        return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.BindingChanged)
    }
    if (session.contextEpochValue() != requestContextEpoch) {
        return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.DocumentChanged)
    }
    let ticket = expectedSelection ?? session.freezeSelectionTicket()
    let range = session.selection16()
    if (!session.selectionTicketMatches(ticket) || (expectedSelection.isSome() && range[0] == range[1])) {
        return cjguiContextTextHitRefusal(CjguiContextTextHitOutcome.SelectionUnavailable)
    }
    return CjguiContextTextHitAdoption(CjguiContextTextHitOutcome.Adopted,
        Some(CjguiContextTextHitTicket(requestId, acceptedSceneVersion, currentBindingEpoch,
            ticket.contextEpoch, ticket, range[0], range[1], proxyStart16, proxyEnd16,
            acceptedNode.nodeId, acceptedNode.resourceId, acceptedNode.nodeKind,
            acceptedNode.identityKey, acceptedNode.value)))
}

/// Observable state of one restored-command handoff. `Dispatching` exists so a
/// reentrant second invocation can never observe a dispatchable state.
public enum CjguiContextRestoreIntentState {
    | Idle
    | Registered
    | AwaitingRestore
    | AwaitingInstallation
    | Ready
    | Dispatching
    | Consumed
    | Stale
    | Unavailable
}

public func cjguiContextRestoreIntentStateCode(state: CjguiContextRestoreIntentState): String {
    return match (state) {
        case CjguiContextRestoreIntentState.Idle => "idle"
        case CjguiContextRestoreIntentState.Registered => "registered"
        case CjguiContextRestoreIntentState.AwaitingRestore => "awaiting_restore"
        case CjguiContextRestoreIntentState.AwaitingInstallation => "awaiting_installation"
        case CjguiContextRestoreIntentState.Ready => "ready"
        case CjguiContextRestoreIntentState.Dispatching => "dispatching"
        case CjguiContextRestoreIntentState.Consumed => "consumed"
        case CjguiContextRestoreIntentState.Stale => "stale"
        case CjguiContextRestoreIntentState.Unavailable => "unavailable"
    }
}

/// One versioned, single-use handoff for a restored context command. The
/// consumer registers the command exactly like the source-input path; this
/// value carries the request id, command id, accepted scene version, binding
/// epoch, frozen ticket and source snapshot across the menu dismissal. The
/// caller installs the selection/focus, then `admit` accepts at most one
/// canonical history invocation. Every other observation returns a named
/// stale/unavailable/duplicate code and never dispatches.
public class CjguiContextRestoreIntent {
    public let requestId: Int64
    public let commandId: String
    public let sceneVersion: Int64
    public let bindingEpoch: UInt64
    public let ticket: CjguiTextSelectionTicket
    public let before: CjguiSourceSelectionSnapshot
    private var stateValue: CjguiContextRestoreIntentState = CjguiContextRestoreIntentState.Idle
    private var restoreIdValue: Int64 = -1
    private var outcomeValue: String = "idle"
    private var admissionCountValue: Int64 = 0
    private var applicationCountValue: Int64 = 0

    init(requestId: Int64, commandId: String, sceneVersion: Int64, bindingEpoch: UInt64,
        ticket: CjguiTextSelectionTicket, before: CjguiSourceSelectionSnapshot) {
        this.requestId = requestId
        this.commandId = commandId
        this.sceneVersion = sceneVersion
        this.bindingEpoch = bindingEpoch
        this.ticket = ticket
        this.before = before
    }

    public func state(): CjguiContextRestoreIntentState { return stateValue }
    public func outcome(): String { return outcomeValue }
    public func restoreId(): Int64 { return restoreIdValue }
    /// 0 or 1 for the lifetime of this intent. A second admission is refused.
    public func admissionCount(): Int64 { return admissionCountValue }
    /// 0 or 1 for the lifetime of this intent. Settled after `apply` returns.
    public func applicationCount(): Int64 { return applicationCountValue }

    public func isActive(): Bool {
        return match (stateValue) {
            case CjguiContextRestoreIntentState.Idle | CjguiContextRestoreIntentState.Consumed | CjguiContextRestoreIntentState.Stale | CjguiContextRestoreIntentState.Unavailable => false
            case _ => true
        }
    }

    private func poison(state: CjguiContextRestoreIntentState, reason: String): String {
        stateValue = state
        outcomeValue = reason
        return reason
    }

    /// Start the handoff. A stale ticket, rebind or changed document version is
    /// rejected here, before the menu can declare the command.
    func start(session: CjguiTextSession): String {
        match (stateValue) {
            case CjguiContextRestoreIntentState.Idle => ()
            case _ => return this.poison(CjguiContextRestoreIntentState.Unavailable, "restore_intent_already_started")
        }
        if (!session.isBound()) { return this.poison(CjguiContextRestoreIntentState.Unavailable, "session_unbound") }
        if (session.contextEpochValue() != ticket.contextEpoch) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "context_epoch_stale")
        }
        if (ticket.contentVersion != before.version) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "source_version_stale")
        }
        if (!session.selectionTicketMatches(ticket)) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "selection_ticket_stale")
        }
        stateValue = CjguiContextRestoreIntentState.Registered
        outcomeValue = "registered"
        return ""
    }

    /// Mark that the consumer accepted the menu dismissal and the request is
    /// waiting for the selection proxy request to be queued. Returns true only
    /// on the first transition, so the caller can log once.
    func awaitRestore(): Bool {
        return match (stateValue) {
            case CjguiContextRestoreIntentState.Registered =>
                stateValue = CjguiContextRestoreIntentState.AwaitingRestore
                outcomeValue = "awaiting_restore"
                true
            case _ => false
        }
    }

    /// Record the selection-restore request id produced by the accepted menu
    /// dismissal. A negative id makes the handoff explicitly unavailable.
    func dismiss(restoreId: Int64): Unit {
        return match (stateValue) {
            case CjguiContextRestoreIntentState.Consumed | CjguiContextRestoreIntentState.Stale | CjguiContextRestoreIntentState.Unavailable => ()
            case _ =>
                restoreIdValue = restoreId
                if (restoreId < 0) {
                    stateValue = CjguiContextRestoreIntentState.Unavailable
                    outcomeValue = "menu_restore_unavailable"
                } else {
                    stateValue = CjguiContextRestoreIntentState.AwaitingInstallation
                    outcomeValue = "awaiting_installation"
                }
        }
    }

    /// Fold one `selectionRestoreState` observation into the handoff. The
    /// installed state is the only one that arms dispatch; every terminal
    /// non-installed state is a named unavailable result.
    func observeRestoreState(value: String): Unit {
        match (stateValue) {
            case CjguiContextRestoreIntentState.Consumed | CjguiContextRestoreIntentState.Stale | CjguiContextRestoreIntentState.Unavailable => return
            case _ => ()
        }
        match (value) {
            case "pending" =>
                stateValue = CjguiContextRestoreIntentState.AwaitingInstallation
                outcomeValue = "awaiting_installation"
            case "need_prepare_installation" =>
                stateValue = CjguiContextRestoreIntentState.AwaitingInstallation
                outcomeValue = "awaiting_prepare_installation"
            case "installed" =>
                stateValue = CjguiContextRestoreIntentState.Ready
                outcomeValue = "ready"
            case _ =>
                stateValue = CjguiContextRestoreIntentState.Unavailable
                outcomeValue = "restore_${value}"
        }
    }

    /// Admit the one canonical invocation. Empty means admitted; every other
    /// value is a named refusal. `restored_command_not_ready` is a wait, not a
    /// terminal state, and must not be cancelled by the caller.
    func admit(session: CjguiTextSession, bindingEpoch: UInt64, sceneVersion: Int64,
        restoreId: Int64, installedRequestId: Int64, installedContextEpoch: Int64,
        installedSelection: CjguiSourceSelectionSnapshot): String {
        match (stateValue) {
            case CjguiContextRestoreIntentState.Dispatching | CjguiContextRestoreIntentState.Consumed => return "restored_command_duplicate"
            case CjguiContextRestoreIntentState.Stale | CjguiContextRestoreIntentState.Unavailable => return outcomeValue
            case CjguiContextRestoreIntentState.Ready => ()
            case _ => return "restored_command_not_ready"
        }
        if (restoreId < 0 || restoreId != restoreIdValue || installedRequestId != restoreId) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "restore_identity_stale")
        }
        if (bindingEpoch != this.bindingEpoch) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "binding_changed")
        }
        if (sceneVersion < this.sceneVersion) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "scene_regressed")
        }
        if (installedContextEpoch != ticket.contextEpoch) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "context_epoch_changed")
        }
        if (!cjguiSameSourceChoice(installedSelection, before)) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "source_selection_changed")
        }
        if (!session.isBound() || session.contextEpochValue() != ticket.contextEpoch) {
            return this.poison(CjguiContextRestoreIntentState.Stale, "document_changed")
        }
        stateValue = CjguiContextRestoreIntentState.Dispatching
        admissionCountValue += 1
        outcomeValue = "dispatching"
        return ""
    }

    /// Settle the admitted invocation. This runs once; `Dispatching` is the
    /// only accepted source state. A refused history operation is explicit.
    func settle(applied: Bool, reason: String): Unit {
        return match (stateValue) {
            case CjguiContextRestoreIntentState.Dispatching =>
                applicationCountValue += 1
                if (applied) {
                    stateValue = CjguiContextRestoreIntentState.Consumed
                    outcomeValue = "applied"
                } else {
                    stateValue = CjguiContextRestoreIntentState.Unavailable
                    outcomeValue = if (reason.size > 0) { reason } else { "apply_refused" }
                }
            case _ => ()
        }
    }

    /// Cancel a handoff that never reached admission (superseded request,
    /// closing window, failed restore). A consumed intent is immutable.
    func cancel(reason: String): Unit {
        match (stateValue) {
            case CjguiContextRestoreIntentState.Consumed => ()
            case _ =>
                stateValue = CjguiContextRestoreIntentState.Unavailable
                outcomeValue = "cancelled:${reason}"
        }
    }
}

/// Evidence from the command's own restoration, which can be a proxy-only
/// reinstall or a source transfer. Only the latter carries transfer custody.
class CjguiContextMenuReturnReceipt {
    let requestId: Int64
    let windowSession: UInt64
    let bindingEpoch: UInt64
    let sourceContextEpoch: Int64
    let sourceSelection: CjguiSourceSelectionSnapshot
    let targetNodeId: Int64
    let targetResourceId: Int64
    let targetNodeKind: Int64
    let targetBody: String
    let transferId: UInt64

    init(requestId: Int64, windowSession: UInt64, bindingEpoch: UInt64, sourceContextEpoch: Int64,
        sourceSelection: CjguiSourceSelectionSnapshot, targetNodeId: Int64, targetResourceId: Int64,
        targetNodeKind: Int64, targetBody: String, transferId!: UInt64 = 0u64) {
        this.requestId = requestId
        this.windowSession = windowSession
        this.bindingEpoch = bindingEpoch
        this.sourceContextEpoch = sourceContextEpoch
        this.sourceSelection = sourceSelection
        this.targetNodeId = targetNodeId
        this.targetResourceId = targetResourceId
        this.targetNodeKind = targetNodeKind
        this.targetBody = targetBody
        this.transferId = transferId
    }

    static func fromTransfer(value: CjguiInstalledSelectionCompletion): CjguiContextMenuReturnReceipt {
        return CjguiContextMenuReturnReceipt(value.requestId, value.windowSession, value.targetBindingEpoch,
            value.sourceContextEpoch, value.sourceSelection, value.targetNodeId, value.targetResourceId,
            value.targetNodeKind, value.targetBody, transferId: value.transferId)
    }
}
