package cjgui

import std.env.*

/// NAVIGATE (native `eventKind == 35`) key routing for the composable window
/// pump, split out of `CjguiComposableUiWindow.pumpWithRefreshPolicy`.
///
/// Native recognizes only a navigation gesture and its target; Cangjie resolves
/// the current stable-key range, classifies the key against the facts the window
/// already accepted, and hands the decision back. The window stays the single
/// writer of every private fact it declares: its source-click, owner-handoff,
/// caret-receipt, plain-selection, tab-title and split-step entries are still
/// called by the host at their original point in the sequence. Every declaration
/// here is package-private and no helper takes a function value, so this file
/// allocates no closure.

/// Which non-ordinary text route a NAVIGATE payload names before any editor
/// session runs. `Plain` keeps the ordinary key path, including the owned-text
/// plain-intent handler and the presentation navigation consumers.
enum CjguiPumpKeyTextRoute {
    | Plain
    | SourceMirrorClick
    | SourceReadingClick
    | SelectionInstallPending
}

/// The route a native key text selects. The product still owns what a source
/// click reads; the framework only recognizes its own refusal marker, so a
/// pending selection install cannot be mistaken for an ordinary key.
func cjguiPumpKeyTextRoute(text: String): CjguiPumpKeyTextRoute {
    if (text == "source_mirror_click") { return CjguiPumpKeyTextRoute.SourceMirrorClick }
    if (text.startsWith("source_reading_click:")) { return CjguiPumpKeyTextRoute.SourceReadingClick }
    if (text.startsWith("selection_install_pending:")) {
        return CjguiPumpKeyTextRoute.SelectionInstallPending
    }
    return CjguiPumpKeyTextRoute.Plain
}

/// The accepted-layout node a NAVIGATE addresses, resolved through the stable
/// input identity so a recycled/off-screen row cannot pass for the prior
/// materialized index.
func cjguiPumpKeyNavigationTarget(scene: CjguiComposableUiScene,
    event: InternalRendererPumpResult): CjguiComposableUiLayoutNode {
    if (event.nodeId == 0u64) { return CjguiComposableUiLayoutNode.missing() }
    return scene.resolveInput(Int64(event.nodeId), event.resourceId, Int64(event.nodeKind),
        Int64(event.projectionVersion))
}

/// A tab TITLE owns Left/Right inside its OWN accepted group: the focus moves to
/// the next ENABLED title and nothing else moves, so selecting a page stays the
/// ordinary ACTIVATE interaction. A pointer-reporting, non-input presentation
/// node resolves through the pointer-target path instead: it owns caret intents
/// but is deliberately not an editable input.
func cjguiPumpKeyNavigateOwnedTarget(scene: CjguiComposableUiScene, event: InternalRendererPumpResult,
    resolved: CjguiComposableUiLayoutNode): CjguiComposableUiLayoutNode {
    if (event.nodeId == 0u64 || resolved.nodeId == Int64(event.nodeId)) { return resolved }
    return scene.resolvePointerTarget(Int64(event.nodeId), event.resourceId, Int64(event.nodeKind),
        Int64(event.projectionVersion))
}

/// Whether the accepted node is exactly the input surface this window's owned
/// text session is bound to.
func cjguiPumpKeySessionSurface(event: InternalRendererPumpResult, resolved: CjguiComposableUiLayoutNode,
    sessionNodeId: Int64, sessionResourceId: Int64, sessionNodeKind: Int64): Bool {
    return resolved.nodeId == Int64(event.nodeId) && Int64(event.nodeId) == sessionNodeId &&
        event.resourceId == sessionResourceId && Int64(event.nodeKind) == sessionNodeKind
}

/// The one plain text intent a NAVIGATE key expresses. A missing result keeps
/// the intent for the presentation consumers: the framework never invents a
/// document/range move for a key it does not own.
func cjguiPumpKeyPlainIntent(text: String, sessionSurface: Bool, shiftHeld: Bool,
    modifierFlags: Int64, nodeKind: Int64): ?CjguiTextPlainIntent {
    if (text == "deleteBackward") { return Some(CjguiTextPlainIntent.DeleteBackward) }
    if (text == "deleteForward") { return Some(CjguiTextPlainIntent.DeleteForward) }
    // A single-line field has the same line and document boundaries.
    if (sessionSurface && (text == "home" || text == "end") &&
        ((modifierFlags & 0x040000) != 0 ||
        nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT)) {
        if (text == "home") {
            return Some(if (shiftHeld) { CjguiTextPlainIntent.ExtendDocumentStart }
                else { CjguiTextPlainIntent.MoveDocumentStart })
        }
        return Some(if (shiftHeld) { CjguiTextPlainIntent.ExtendDocumentEnd }
            else { CjguiTextPlainIntent.MoveDocumentEnd })
    }
    if (text == "left") {
        return Some(if (shiftHeld) { CjguiTextPlainIntent.ExtendLeft }
            else { CjguiTextPlainIntent.MoveLeft })
    }
    if (text == "right") {
        return Some(if (shiftHeld) { CjguiTextPlainIntent.ExtendRight }
            else { CjguiTextPlainIntent.MoveRight })
    }
    return None
}

/// How one visual-navigation verdict ends the intent. Astra 终态分发
/// (2026-09-30): the visual handler yields a FINAL state — Success, AtBoundary,
/// NeedPrepare and Refused all end the intent and must not fall back to a logical
/// move or the platform default; only `NotApplicable` keeps the old path
/// (`terminate = false`).
struct CjguiPumpKeyCaretStep {
    let terminate: Bool
    let atBoundary: Bool

    init(terminate: Bool, atBoundary: Bool) {
        this.terminate = terminate
        this.atBoundary = atBoundary
    }
}

func cjguiPumpKeyCaretStep(disposition: CjguiPlainIntentDisposition): CjguiPumpKeyCaretStep {
    match (disposition) {
        case NotApplicable => return CjguiPumpKeyCaretStep(false, false)
        case AtBoundary => return CjguiPumpKeyCaretStep(true, true)
        case _ => return CjguiPumpKeyCaretStep(true, false)
    }
}

/// A tab TITLE that owns its navigation keys inside one accepted group.
func cjguiPumpKeyTabsTitleOwned(node: CjguiComposableUiLayoutNode, nodeId: Int64, text: String): Bool {
    return node.nodeId == nodeId && node.isTabTitle() && node.isEnabled &&
        (text == "left" || text == "right" || text == "pageUp" || text == "pageDown" ||
        text == "up" || text == "down")
}

/// A visible scrollbar consumes the same navigation keys as the scroll area it
/// projects; both write the shared viewport.
func cjguiPumpKeyScrollbarOwned(node: CjguiComposableUiLayoutNode, nodeId: Int64, text: String,
    hasViewport: Bool): Bool {
    return node.nodeId == nodeId && hasViewport &&
        (text == "up" || text == "down" || text == "left" || text == "right" ||
        text == "pageUp" || text == "pageDown")
}

/// Whether the visible scrollbar (if any) owns this key, and whether its step
/// really moved the shared viewport.
struct CjguiPumpKeyScrollbarStep {
    let owns: Bool
    let applied: Bool

    init(owns: Bool, applied: Bool) {
        this.owns = owns
        this.applied = applied
    }
}

func cjguiPumpKeyScrollbarStep(pointerInput: CjguiWindowPointerInput,
    scrollState: CjguiWindowScrollState, node: CjguiComposableUiLayoutNode, nodeId: Int64,
    text: String): CjguiPumpKeyScrollbarStep {
    let viewport = pointerInput.scrollbarViewportFor(node)
    if (!cjguiPumpKeyScrollbarOwned(node, nodeId, text, viewport.isSome())) {
        return CjguiPumpKeyScrollbarStep(false, false)
    }
    match (viewport) {
        case Some(value) => return CjguiPumpKeyScrollbarStep(true,
            scrollState.applyScrollbarKeyboardStep(value, text))
        case None => return CjguiPumpKeyScrollbarStep(true, false)
    }
}

/// A presentation TEXT node that owns caret intents without being an editable
/// input: the product resolves them against its own SourceMap. Tab is the
/// product's own intent (e.g. table cell navigation), never a framework key.
func cjguiPumpKeyCaretIntentOwned(node: CjguiComposableUiLayoutNode, nodeId: Int64, text: String): Bool {
    return node.nodeId == nodeId && node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
        node.style.pointerInteractive &&
        (text == "deleteBackward" || text == "deleteForward" || text == "left" || text == "right" ||
        text == "up" || text == "down" || text == "nextCell" || text == "select_all" ||
        text == "undo" || text == "redo")
}

/// The presentation consumers the framework forwards navigation to: a scroll
/// area for every key, a split handle or slider only for the four axis keys.
func cjguiPumpKeyPresentationOwned(node: CjguiComposableUiLayoutNode, nodeId: Int64, sessionToken: UInt64): Bool {
    if (node.nodeId != nodeId) { return false }
    if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) { return true }
    if (node.nodeKind != CJGUI_COMPOSABLE_UI_SPLIT_HANDLE && node.nodeKind != CJGUI_COMPOSABLE_UI_SLIDER) {
        return false
    }
    let text = internalRendererFormEventText(sessionToken)
    return text == "left" || text == "right" || text == "up" || text == "down"
}

/// The one navigation event shape. The keyDown that produced it carries its own
/// modifiers (Shift extends a range, Command marks select-all); a
/// programmatic/AX navigation is enqueued with zero and never inherits a mouse
/// gesture's state.
func cjguiPumpKeyNavigationEvent(node: CjguiComposableUiLayoutNode, text: String,
    event: InternalRendererPumpResult): CjguiComposableUiEvent {
    return CjguiComposableUiEvent(node, 35, text, 0, 0, Int64(event.projectionVersion),
        modifierFlags: event.modifierFlags,
        inputSessionGeneration: event.inputSessionGeneration,
        inputSequence: event.inputSequence,
        inputPreviousSequence: event.inputPreviousSequence)
}

/// The one plain-intent trace line: accepted body, zero-write selection intent or
/// named refusal, with the exact selection the common handler reported.
func cjguiPumpKeyTracePlainIntent(text: String, outcome: CjguiPlainIntentOutcome): Unit {
    getStdOut().writeln("CJGUI_PLAIN_INTENT text=${text} " +
        "handled=${outcome.handled} wrote_owner=${outcome.wroteOwner} " +
        "reason=${outcome.reason} sel=${outcome.selectionStart16}:${outcome.selectionEnd16}")
    getStdOut().flush()
}

/// The named refusal of a key the window cannot route while a selection install
/// is still pending: no owner write, one recorded range decision.
func cjguiPumpKeyTraceSelectionInstallPending(event: InternalRendererPumpResult): Unit {
    getStdOut().writeln("CJGUI_INPUT_REFUSED reason=selection_install_pending " +
        "node=${event.nodeId} scene=${event.projectionVersion} wrote_owner=false")
    getStdOut().flush()
}
