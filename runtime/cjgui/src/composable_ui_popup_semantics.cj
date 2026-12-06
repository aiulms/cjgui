package cjgui

import std.collection.*

// Wave 14 U2: accepted popup semantics and its focus/return transition.
//
// A popup is not just "a layer appeared". One accepted transition binds the
// stable opener, the popup role, the open/expanded state, the named target (a
// menu or dialog whose `semanticParentKey` names the opener), the initial
// keyboard target, the close action and the return bookmark. The ledger below
// derives that transition from an ACCEPTED layer snapshot only. A superseded
// snapshot or a replacement declaration invalidates the old transition, so a
// stale transition can never publish a second focus/announcement fact.

/// Close reasons carried by an accepted popup transition. They are printable
/// tokens, never native event numbers.
public let CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE: String = "escape"

public let CJGUI_COMPOSABLE_UI_POPUP_CLOSE_OUTSIDE: String = "outside"

public let CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ACTIVATE: String = "activate"

public let CJGUI_COMPOSABLE_UI_POPUP_CLOSE_PARENT: String = "parent_closed"

public let CJGUI_COMPOSABLE_UI_POPUP_CLOSE_SUPERSEDED: String = "superseded"

/// A layer disappeared from an accepted scene without an explicit reason.
public let CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ACCEPTED: String = "accepted_close"

/// The transport role an ordinary layer kind projects. A declared role on the
/// layer root always wins; this is the compatibility fallback for layers built
/// before U2.
public func cjguiComposableUiPopupRoleForLayerKind(layerKind: String): Int64 {
    if (layerKind == "dialog") {
        return CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG
    }
    if (layerKind == "menu" || layerKind == "popup") {
        return CJGUI_COMPOSABLE_UI_SEMANTIC_MENU
    }
    return CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO
}

public func cjguiComposableUiPopupTriggerRoleValid(role: Int64): Bool {
    return role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON ||
        role == CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON
}

public func cjguiComposableUiPopupTargetRoleValid(role: Int64): Bool {
    return role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU || role == CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG
}

/// The role-specific declaration rule shared by preparation, the scene
/// validator and native metadata staging. Roles 0..7 return empty: their
/// historical contract is unchanged.
public func cjguiComposableUiPopupRoleIssue(role: Int64, key: String, label: String, parentKey: String,
    expandable: Bool, expanded: Bool): String {
    if (role < CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON || role > CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE) {
        return ""
    }
    if (expanded && !expandable) {
        return "popup_expanded_without_expandable"
    }
    if (cjguiComposableUiPopupTriggerRoleValid(role)) {
        // A generic trigger must advertise that it can expand; the accepted
        // scene decides whether it is currently expanded.
        if (!expandable) {
            return "popup_trigger_not_expandable"
        }
        return ""
    }
    if (key.isEmpty()) {
        return "popup_target_key_missing"
    }
    if (parentKey.isEmpty()) {
        return "popup_parent_key_missing"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG && label.isEmpty()) {
        return "popup_dialog_name_missing"
    }
    return ""
}

/// Stable key of one accepted node reference. A scoped identity uses its
/// canonical scope/key; a manual reference uses its resolved numeric identity.
/// This is the same key a popup target writes into `semanticParentKey`, so a
/// declaration never depends on a transient layout position.
public func cjguiComposableUiPopupReferenceKey(reference: CjguiComposableUiNodeReference): String {
    if (let Some(identity) <- reference.scopedIdentity()) {
        if (identity.isValid()) {
            return identity.canonicalKey()
        }
        return ""
    }
    return if (reference.manualNodeId() >= 0) { "node-${reference.manualNodeId()}" } else { "" }
}

/// Declare one menu/popup trigger. The caller owns when the popup is open;
/// `expanded` must be the state of the SAME declaration revision that mounts
/// the layer. The helper never opens anything or changes business state.
public func cjguiComposableUiDeclarePopupTrigger(node: CjguiComposableUiNode, key: String,
    role!: Int64 = CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON, label!: String = "", expanded!: Bool = false): String {
    if (!cjguiComposableUiPopupTriggerRoleValid(role)) {
        return "popup_trigger_role_invalid"
    }
    if (key.isEmpty()) {
        return "popup_trigger_key_missing"
    }
    node.semanticRole = role
    node.semanticKey = key
    node.semanticExpandable = true
    node.semanticExpanded = expanded
    if (label.size > 0) { node.semanticLabel = label }
    return ""
}

/// Name an action control that opens a dialog (for example `查找规则`). The
/// control keeps its action role; only its stable key participates in the
/// dialog's `semanticParentKey` relationship.
public func cjguiComposableUiDeclarePopupOpener(node: CjguiComposableUiNode, key: String,
    label!: String = ""): String {
    if (key.isEmpty()) {
        return "popup_opener_key_missing"
    }
    node.semanticKey = key
    if (label.size > 0) { node.semanticLabel = label }
    return ""
}

/// Declare the owned menu root mounted by a trigger. `openerKey` must be the
/// trigger's stable key, not a layout node id.
public func cjguiComposableUiDeclareMenuLayer(node: CjguiComposableUiNode, key: String,
    openerKey: String, label!: String = ""): String {
    if (key.isEmpty()) {
        return "popup_target_key_missing"
    }
    if (openerKey.isEmpty()) {
        return "popup_parent_key_missing"
    }
    node.semanticRole = CJGUI_COMPOSABLE_UI_SEMANTIC_MENU
    node.semanticKey = key
    node.semanticParentKey = openerKey
    if (label.size > 0) { node.semanticLabel = label }
    return ""
}

/// Declare one item of an owned menu. The item's parent is the menu key.
public func cjguiComposableUiDeclareMenuItem(node: CjguiComposableUiNode, key: String,
    menuKey: String, label!: String = ""): String {
    if (key.isEmpty()) {
        return "popup_target_key_missing"
    }
    if (menuKey.isEmpty()) {
        return "popup_parent_key_missing"
    }
    node.semanticRole = CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM
    node.semanticKey = key
    node.semanticParentKey = menuKey
    if (label.size > 0) { node.semanticLabel = label }
    return ""
}

/// Declare a named dialog destination. The dialog permanently advertises that
/// it is expandable/expanded while mounted; its presence in the accepted scene
/// is the open state.
public func cjguiComposableUiDeclareDialog(node: CjguiComposableUiNode, key: String,
    openerKey: String, label: String): String {
    if (key.isEmpty()) {
        return "popup_target_key_missing"
    }
    if (openerKey.isEmpty()) {
        return "popup_parent_key_missing"
    }
    if (label.isEmpty()) {
        return "popup_dialog_name_missing"
    }
    node.semanticRole = CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG
    node.semanticKey = key
    node.semanticParentKey = openerKey
    node.semanticLabel = label
    node.semanticExpandable = true
    node.semanticExpanded = true
    return ""
}

/// One accepted popup transition. While open it is the single binding of
/// opener, role, expanded state, named target, initial keyboard focus and
/// return bookmark. A superseded or closed transition stays readable but
/// `isCurrent()` is false, so a late observer cannot replay it.
public class CjguiComposableUiPopupTransition {
    public let transitionId: Int64
    /// Monotonic accepted-snapshot generation. A larger generation never
    /// reactivates an older transition.
    public let generation: Int64
    public let openerKey: String
    public let openerNodeId: Int64
    public let openerRole: Int64
    public let layerId: String
    public let layerKind: String
    public let popupRole: Int64
    public let targetKey: String
    public let targetLabel: String
    public let parentKey: String
    public let initialFocusNodeId: Int64
    public let returnNodeId: Int64
    public let returnSelectionStart: Int64
    public let returnSelectionEnd: Int64
    public let returnSemanticId: String
    public let acceptedSceneVersion: Int64
    /// 0 for a top-level popup, 1 for a popup opened by a menu inside another
    /// popup, and so on. Closing an inner popup restores its own opener.
    public let nestedDepth: Int64
    /// Empty exactly when the declaration and its accepted destination agree.
    public let issue: String
    private let returnBookmarkValue: ?CjguiComposableUiPageFocusBookmark
    private var expandedValue: Bool
    private var closedValue: Bool = false
    private var closeReasonValue: String = ""
    private var supersededValue: Bool = false

    init(transitionId: Int64, generation: Int64, openerKey: String, openerNodeId: Int64, openerRole: Int64,
        layerId: String, layerKind: String, popupRole: Int64, targetKey: String, targetLabel: String,
        parentKey: String, initialFocusNodeId: Int64, returnNodeId: Int64,
        returnBookmark: ?CjguiComposableUiPageFocusBookmark, acceptedSceneVersion: Int64,
        nestedDepth: Int64, issue: String) {
        this.transitionId = transitionId
        this.generation = generation
        this.openerKey = openerKey
        this.openerNodeId = openerNodeId
        this.openerRole = openerRole
        this.layerId = layerId
        this.layerKind = layerKind
        this.popupRole = popupRole
        this.targetKey = targetKey
        this.targetLabel = targetLabel
        this.parentKey = parentKey
        this.initialFocusNodeId = initialFocusNodeId
        this.returnNodeId = returnNodeId
        this.returnBookmarkValue = returnBookmark
        this.returnSelectionStart = match (returnBookmark) {
            case Some(value) => value.selectionStart
            case None => -1
        }
        this.returnSelectionEnd = match (returnBookmark) {
            case Some(value) => value.selectionEnd
            case None => -1
        }
        this.returnSemanticId = match (returnBookmark) {
            case Some(value) => value.semanticId
            case None => ""
        }
        this.acceptedSceneVersion = acceptedSceneVersion
        this.nestedDepth = nestedDepth
        this.issue = issue
        this.expandedValue = true
    }

    func returnBookmark(): ?CjguiComposableUiPageFocusBookmark {
        return returnBookmarkValue
    }

    public func isExpanded(): Bool {
        return expandedValue
    }

    public func isOpen(): Bool {
        return !closedValue && closeReasonValue.isEmpty() && !supersededValue
    }

    public func isSuperseded(): Bool {
        return supersededValue
    }

    /// The one predicate an accepted-transition observer must check before it
    /// publishes focus or an announcement for this popup.
    public func isCurrent(): Bool {
        return this.isOpen() && issue.isEmpty()
    }

    public func closeReason(): String {
        return closeReasonValue
    }

    func markClosed(reason: String): Unit {
        closeReasonValue = reason
        closedValue = true
        expandedValue = false
    }

    func markSuperseded(reason: String): Unit {
        closeReasonValue = reason
        closedValue = true
        supersededValue = true
        expandedValue = false
    }

    public func describe(): String {
        return "id=${transitionId} gen=${generation} opener=${openerKey} layer=${layerId} " +
            "role=${popupRole} expanded=${this.isExpanded()} target=${targetKey} parent=${parentKey} " +
            "focus=${initialFocusNodeId} return=${returnNodeId} sel=${returnSelectionStart}:${returnSelectionEnd} " +
            "reason=${closeReasonValue} superseded=${supersededValue} issue=${issue}"
    }
}

/// The accepted popup transition ledger. It is driven only by an accepted
/// layer snapshot; preparation never mutates it. Open entries are bounded and
/// closed entries retain a short history so a late observer can prove that its
/// reference was superseded rather than merely missing.
class CjguiPopupTransitionLedger {
    private let openTransitions = ArrayList<CjguiComposableUiPopupTransition>()
    private let recentTransitions = ArrayList<CjguiComposableUiPopupTransition>()
    private var nextTransitionIdValue: Int64 = 1
    private var nextGenerationValue: Int64 = 1
    private var pendingCloseReasonValue: String = ""
    private var acceptedVersionValue: Int64 = -1

    func nextTransitionId(): Int64 {
        let value = nextTransitionIdValue
        nextTransitionIdValue += 1
        return value
    }

    func nextGeneration(): Int64 {
        let value = nextGenerationValue
        nextGenerationValue += 1
        return value
    }

    /// Name the reason the next disappearing layer should carry. An Escape or
    /// outside dismissal belongs to the top-most closing popup only; any parent
    /// that disappears in the same accepted snapshot closes as `parent_closed`.
    func requestCloseReason(reason: String): Unit {
        pendingCloseReasonValue = reason
    }

    func openTransition(layerId: String): ?CjguiComposableUiPopupTransition {
        for (transition in openTransitions) {
            if (transition.layerId == layerId && transition.isOpen()) { return Some(transition) }
        }
        return None
    }

    func lastTransition(layerId: String): ?CjguiComposableUiPopupTransition {
        var index = recentTransitions.size - 1
        while (index >= 0) {
            if (recentTransitions[index].layerId == layerId) { return Some(recentTransitions[index]) }
            index -= 1
        }
        return None
    }

    func openCount(): Int64 {
        return openTransitions.size
    }

    func acceptedVersion(): Int64 {
        return acceptedVersionValue
    }

    /// A window/session reset invalidates every open transition. Keeping them
    /// alive would let a new session observe a focus fact from the old one.
    func reset(): Unit {
        for (transition in openTransitions) {
            transition.markSuperseded("session_reset")
        }
        openTransitions.clear()
        recentTransitions.clear()
        pendingCloseReasonValue = ""
        acceptedVersionValue = -1
    }

    func openSnapshot(): ArrayList<CjguiComposableUiPopupTransition> {
        return ArrayList<CjguiComposableUiPopupTransition>(openTransitions)
    }

    func recentSnapshot(): ArrayList<CjguiComposableUiPopupTransition> {
        return ArrayList<CjguiComposableUiPopupTransition>(recentTransitions)
    }

    /// Accept one layer snapshot. Newly visible popups open one transition;
    /// disappeared popups close theirs; a changed declaration on the same
    /// layer supersedes the previous transition before replacing it.
    func acceptSnapshot(layers: ArrayList<CjguiComposableUiNode>, scene: CjguiComposableUiScene,
        bookmarkFor: (String) -> ?CjguiComposableUiPageFocusBookmark): Unit {
        let sceneNodes = scene.nodes()
        let visibleIds = ArrayList<String>()
        for (layer in layers) {
            if (!layer.layerId().isEmpty()) { visibleIds.add(layer.layerId()) }
        }
        // Close top-down so the explicit dismissal reason belongs to the
        // top-most popup. A parent that disappears in the same snapshot then
        // carries `parent_closed` instead of stealing that reason.
        var topClosingIndex: Int64 = -1
        var scanIndex = openTransitions.size - 1
        while (scanIndex >= 0) {
            if (!visibleIds.contains(openTransitions[scanIndex].layerId)) {
                topClosingIndex = scanIndex
                break
            }
            scanIndex -= 1
        }
        var closeIndex = openTransitions.size - 1
        var explicitReason = pendingCloseReasonValue
        while (closeIndex >= 0) {
            let transition = openTransitions[closeIndex]
            if (!visibleIds.contains(transition.layerId)) {
                let reason = if (explicitReason.size > 0) {
                    let chosen = explicitReason
                    explicitReason = ""
                    chosen
                } else if (closeIndex != topClosingIndex) {
                    CJGUI_COMPOSABLE_UI_POPUP_CLOSE_PARENT
                } else {
                    CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ACCEPTED
                }
                this.closeAt(closeIndex, reason)
            }
            closeIndex -= 1
        }
        pendingCloseReasonValue = ""
        // Open/replace bottom-up in declaration order so nested depth is the
        // number of popups that remain open when this one is installed.
        for (layer in layers) {
            let layerId = layer.layerId()
            if (layerId.isEmpty()) { continue }
            var layerNode: ?CjguiComposableUiLayoutNode = None
            for (node in sceneNodes) {
                if (node.nodeId == layer.nodeId || (!layerId.isEmpty() && node.layerId == layerId)) {
                    layerNode = Some(node)
                    break
                }
            }
            let declaredRole = match (layerNode) {
                case Some(node) => node.semanticRole
                case None => CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO
            }
            let role = if (cjguiComposableUiPopupTargetRoleValid(declaredRole)) {
                declaredRole
            } else {
                cjguiComposableUiPopupRoleForLayerKind(layer.layerKind())
            }
            if (!cjguiComposableUiPopupTargetRoleValid(role)) { continue }
            let previous = this.openTransition(layerId)
            if (let Some(existing) <- previous) {
                if (this.sameDeclaration(existing, layer, layerNode, role, sceneNodes)) { continue }
                this.closeLayer(layerId, CJGUI_COMPOSABLE_UI_POPUP_CLOSE_SUPERSEDED)
            }
            let transition = this.buildTransition(layer, layerNode, role, scene, sceneNodes, bookmarkFor)
            this.install(transition)
        }
        acceptedVersionValue = scene.version
    }

    private func sameDeclaration(previous: CjguiComposableUiPopupTransition, layer: CjguiComposableUiNode,
        layerNode: ?CjguiComposableUiLayoutNode, role: Int64,
        sceneNodes: ArrayList<CjguiComposableUiLayoutNode>): Bool {
        let targetKey = match (layerNode) {
            case Some(node) => if (node.semanticKey.size > 0) { node.semanticKey } else { layer.layerId() }
            case None => layer.layerId()
        }
        let declaredParentKey = match (layerNode) {
            case Some(node) => node.semanticParentKey
            case None => ""
        }
        let opener = this.openerNodeFor(layer, sceneNodes)
        let openerKey = this.effectiveOpenerKey(layer, declaredParentKey, opener)
        return previous.popupRole == role && previous.targetKey == targetKey &&
            previous.openerKey == openerKey &&
            previous.parentKey == (if (declaredParentKey.size > 0) { declaredParentKey } else { openerKey })
    }

    private func openerNodeFor(layer: CjguiComposableUiNode,
        sceneNodes: ArrayList<CjguiComposableUiLayoutNode>): ?CjguiComposableUiLayoutNode {
        let anchor = cjguiResolveLayerAnchor(layer, sceneNodes)
        return if (anchor.nodeId >= 0) { Some(anchor) } else { None }
    }

    /// The declared parent key is the authored opener relationship. A layer
    /// built without that declaration falls back to the opener node's own
    /// stable key, then to its semantic id.
    private func effectiveOpenerKey(layer: CjguiComposableUiNode, declaredParentKey: String,
        opener: ?CjguiComposableUiLayoutNode): String {
        if (declaredParentKey.size > 0) { return declaredParentKey }
        return match (opener) {
            case Some(node) => if (node.semanticKey.size > 0) { node.semanticKey } else { node.identityKey }
            case None => layer.layerAnchorSemanticId()
        }
    }

    private func buildTransition(layer: CjguiComposableUiNode,
        layerNode: ?CjguiComposableUiLayoutNode, role: Int64, scene: CjguiComposableUiScene,
        sceneNodes: ArrayList<CjguiComposableUiLayoutNode>,
        bookmarkFor: (String) -> ?CjguiComposableUiPageFocusBookmark): CjguiComposableUiPopupTransition {
        let layerId = layer.layerId()
        let opener = this.openerNodeFor(layer, sceneNodes)
        let declaredParentKey = match (layerNode) {
            case Some(node) => node.semanticParentKey
            case None => ""
        }
        let openerKey = this.effectiveOpenerKey(layer, declaredParentKey, opener)
        let parentKey = if (declaredParentKey.size > 0) { declaredParentKey } else { openerKey }
        let openerNodeId = match (opener) {
            case Some(node) => node.nodeId
            case None => layer.layerAnchorNodeId()
        }
        let openerRole = match (opener) {
            case Some(node) => node.semanticRole
            case None => CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO
        }
        let targetKey = match (layerNode) {
            case Some(node) => if (node.semanticKey.size > 0) { node.semanticKey } else { layerId }
            case None => layerId
        }
        let targetLabel = match (layerNode) {
            case Some(node) => if (node.semanticLabel.size > 0) { node.semanticLabel } else { node.label }
            case None => ""
        }
        let initialFocusNodeId = this.initialFocusFor(layer, sceneNodes)
        let bookmark = bookmarkFor(layerId)
        var issue = cjguiComposableUiPopupRoleIssue(role, targetKey, targetLabel, parentKey, true, true)
        if (openerKey.isEmpty()) {
            issue = "popup_opener_key_missing"
        } else if (initialFocusNodeId < 0) {
            issue = "popup_initial_focus_missing"
        } else if (let Some(trigger) <- opener) {
            if (trigger.semanticKey.size > 0 && trigger.semanticKey != openerKey) {
                issue = "popup_parent_not_opener"
            } else if (cjguiComposableUiPopupTriggerRoleValid(openerRole)) {
                if (!trigger.semanticExpandable) {
                    issue = "popup_trigger_not_expandable"
                } else if (!trigger.semanticExpanded) {
                    issue = "popup_trigger_not_expanded"
                }
            }
        }
        return CjguiComposableUiPopupTransition(this.nextTransitionId(), this.nextGeneration(), openerKey,
            openerNodeId, openerRole, layerId, layer.layerKind(), role, targetKey, targetLabel, parentKey,
            initialFocusNodeId, openerNodeId, bookmark, scene.version,
            openTransitions.size, issue)
    }

    private func initialFocusFor(layer: CjguiComposableUiNode,
        sceneNodes: ArrayList<CjguiComposableUiLayoutNode>): Int64 {
        let declared = layer.layerInitialFocusNodeId()
        if (declared >= 0) { return declared }
        for (node in sceneNodes) {
            if (node.inputScopeId == layer.layerId() && node.canReceiveFocus()) {
                return node.nodeId
            }
        }
        return -1
    }

    private func install(transition: CjguiComposableUiPopupTransition): Unit {
        if (openTransitions.size >= 16) {
            this.closeAt(0, CJGUI_COMPOSABLE_UI_POPUP_CLOSE_SUPERSEDED)
        }
        openTransitions.add(transition)
        this.remember(transition)
    }

    private func closeLayer(layerId: String, reason: String): Unit {
        var index = openTransitions.size - 1
        while (index >= 0) {
            if (openTransitions[index].layerId == layerId) {
                this.closeAt(index, reason)
                return
            }
            index -= 1
        }
    }

    private func closeAt(index: Int64, reason: String): Unit {
        if (index < 0 || index >= openTransitions.size) { return }
        let transition = openTransitions[index]
        if (reason == CJGUI_COMPOSABLE_UI_POPUP_CLOSE_SUPERSEDED) {
            transition.markSuperseded(reason)
        } else {
            transition.markClosed(reason)
        }
        openTransitions.remove(at: index)
        this.remember(transition)
    }

    private func remember(transition: CjguiComposableUiPopupTransition): Unit {
        var existing = false
        for (candidate in recentTransitions) {
            if (candidate.transitionId == transition.transitionId) { existing = true }
        }
        if (!existing) { recentTransitions.add(transition) }
        while (recentTransitions.size > 32) {
            recentTransitions.remove(at: 0)
        }
    }
}