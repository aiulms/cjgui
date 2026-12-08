package cjgui

/// The owner choice a presentation TEXT proxy currently shows selected.
///
/// `start16`/`end16` are the node-local UTF-16 range the window installed on
/// that proxy for the owner choice; `ticket` is the session selection ticket
/// the same installation committed. The local range is evidence of the
/// installed focus surface, never authority to shorten the owner choice.
struct CjguiInstalledPresentationChoice {
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64
    let value: String
    let start16: Int64
    let end16: Int64
    let ticket: CjguiTextSelectionTicket

    init(nodeId: Int64, resourceId: Int64, nodeKind: Int64, value: String,
        start16: Int64, end16: Int64, ticket: CjguiTextSelectionTicket) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.value = value
        this.start16 = start16
        this.end16 = end16
        this.ticket = ticket
    }

    /// Whether one node-local range event replaces exactly this installed range
    /// on the same accepted surface while the owner choice it was installed
    /// for is still the session's current selection.
    func replacedBy(session: CjguiTextSession, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64): Bool {
        return start16 < end16 && start16 == this.start16 && end16 == this.end16 &&
            nodeId == this.nodeId && resourceId == this.resourceId && nodeKind == this.nodeKind &&
            value == this.value && session.selectionTicketMatches(this.ticket)
    }
}

/// Decide one typed replacement of the session's own installed owner choice.
///
/// A platform without the captured installed-range sideband delivers the
/// replacement of an installed selection as an ordinary node-local range
/// event. Once the window has matched that event against the proxy range it
/// installed for the still-current owner choice, the decision is the
/// session's, like a captured selection input: a whole-document choice
/// replaces through the whole-source owner operation without reading its
/// interior, any other choice through one prepared bounded source range. The
/// node-local range never supplies the endpoints.
func cjguiInstalledChoiceReplacement(session: CjguiTextSession,
    choice: CjguiInstalledPresentationChoice, text: String): CjguiTextSessionEdit {
    let mirror = session.mirrorSnapshot()
    if (!session.selectionTicketMatches(choice.ticket)) {
        return CjguiTextSessionEdit(-1, -1, false, mirror.contentVersion, mirror.mirrorRevision,
            mirror.contextEpoch, "installed_choice_stale")
    }
    let selected = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None =>
            return CjguiTextSessionEdit(-1, -1, false, mirror.contentVersion, mirror.mirrorRevision,
                mirror.contextEpoch, "source_choice_absent")
    }
    let lo = if (selected.anchorByte < selected.focusByte) { selected.anchorByte } else { selected.focusByte }
    let hi = if (selected.anchorByte < selected.focusByte) { selected.focusByte } else { selected.anchorByte }
    if (selected.version != choice.ticket.contentVersion ||
        selected.revision != choice.ticket.selectionRevision || lo < 0 || lo >= hi) {
        return CjguiTextSessionEdit(-1, -1, false, mirror.contentVersion, mirror.mirrorRevision,
            mirror.contextEpoch, "installed_choice_mismatch")
    }
    if (lo == 0) {
        if (let Some(whole) <- session.wholeDocumentChoiceForCurrentSelection(selected.version)) {
            if (whole.byteLength == hi && whole.selectionRevision == selected.revision && whole.isCurrent()) {
                return whole.replace(text, sourceProxyChanged: false)
            }
        }
    }
    let prepared = match (session.prepareSourceRange(selected.version, lo, hi)) {
        case Some(value) => value
        case None =>
            return CjguiTextSessionEdit(-1, -1, false, mirror.contentVersion, mirror.mirrorRevision,
                mirror.contextEpoch, session.lastRejectReason())
    }
    return prepared.replaceAuthorized(text, { => session.selectionTicketMatches(choice.ticket) },
        sourceProxyChanged: false)
}
