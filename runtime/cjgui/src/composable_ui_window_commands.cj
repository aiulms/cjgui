package cjgui

import std.collection.*

/// A declared command whose id starts with this prefix asks the window to open
/// the ordinary context-menu request for its own accepted target. Target,
/// enabled state, scope and shortcut still come from the declaration.
public let CJGUI_CONTEXT_MENU_OPEN_PREFIX: String = "CJGUICONTEXTMENUOPEN:"

class CjguiContextMenuOpenIntent {
    let declared: Bool
    let target: CjguiComposableUiLayoutNode
    init(declared: Bool, target: CjguiComposableUiLayoutNode) {
        this.declared = declared
        this.target = target
    }
}

/// Frozen accepted identity for one secondary-click context request. The
/// application may build a semantic layer from this value, but the window
/// retains the opaque selection ticket and validates it again at install and
/// command dispatch boundaries.
public class CjguiComposableUiContextMenuRequest {
    public let requestId: Int64
    public let layerId: String
    public let nodeId: Int64
    public let resourceId: Int64
    public let nodeKind: Int64
    public let identityKey: String
    public let value: String
    public let projectionVersion: Int64
    public let hostLocalX: Int64
    public let hostLocalY: Int64
    public let bindingEpoch: UInt64
    public let contextEpoch: Int64
    public let sourceVersion: Int64
    public let selectionRevision: Int64
    public let selectionAnchor16: Int64
    public let selectionFocus16: Int64
    // Source selection and presentation proxy selection have different units
    // of context. Only an exact native read may freeze a presentation range.
    let proxySelectionStart16: Int64
    let proxySelectionEnd16: Int64
    let selectionTicket: ?CjguiTextSelectionTicket
    init(requestId: Int64, node: CjguiComposableUiLayoutNode, projection: Int64, x: Int64, y: Int64,
        binding: UInt64, ticket: ?CjguiTextSelectionTicket, context: Int64, source: Int64,
        revision: Int64, anchor: Int64, focus: Int64, proxyStart: Int64, proxyEnd: Int64) {
        this.requestId = requestId
        this.layerId = "context-menu-${requestId}"
        this.nodeId = node.nodeId
        this.resourceId = node.resourceId
        this.nodeKind = node.nodeKind
        this.identityKey = node.identityKey
        this.value = node.value
        this.projectionVersion = projection
        this.hostLocalX = x
        this.hostLocalY = y
        this.bindingEpoch = binding
        this.contextEpoch = context
        this.sourceVersion = source
        this.selectionRevision = revision
        this.selectionAnchor16 = anchor
        this.selectionFocus16 = focus
        this.proxySelectionStart16 = proxyStart
        this.proxySelectionEnd16 = proxyEnd
        this.selectionTicket = ticket
    }
}

/// Optional typed consumer for the framework's secondary-click intent. It
/// only updates the caller's declarative projection; commands return through
/// `invokeContextMenuCommand` on the window.
public interface CjguiComposableUiContextMenuRequestHandler {
    func requestContextMenu(request: CjguiComposableUiContextMenuRequest): Bool
    func contextMenuRequestEnded(requestId: Int64, reason: String): Unit { }
}

/// Experimental normalized shortcut declaration. Plain navigation keys require
/// an explicit command focus scope; printable input stays with the text service.
/// `encoded()` is an internal wire value, not a platform object or callback.
public class CjguiComposableUiShortcut {
    public let key: String
    public let usesCommand: Bool
    public let usesShift: Bool
    public let usesOption: Bool
    public let usesControl: Bool

    public init(key: String, usesCommand!: Bool = true, usesShift!: Bool = false, usesOption!: Bool = false,
        usesControl!: Bool = false) {
        this.key = key
        this.usesCommand = usesCommand
        this.usesShift = usesShift
        this.usesOption = usesOption
        this.usesControl = usesControl
    }

    public func isValid(): Bool {
        if (usesCommand) { return key.size == 1 }
        // Tab variants can be declared by a scoped active text editor.
        if (key == "tab") { return !usesOption && !usesControl }
        return !usesShift && !usesOption && !usesControl &&
            (key == "up" || key == "down" || key == "enter" || key == "escape")
    }

    public func encoded(): String {
        var value = "shortcut:"
        if (usesControl) {
            value += "control+"
        }
        if (usesOption) {
            value += "option+"
        }
        if (usesShift) {
            value += "shift+"
        }
        if (usesCommand) {
            value += "command+"
        }
        return value + key
    }
}

/// Experimental semantic command bound by an application to one existing
/// interactive control. The command id is stable application vocabulary;
/// availability and optional scope are resolved against the accepted Cangjie
/// scene when the gesture arrives. The native side never receives a business
/// callback or action name.
/// Experimental completion dependency for an explicitly declared command.
/// DocumentHistoryOwnerReceipt is for real document-history owner transactions;
/// it never authorizes coordinate input. Unsupported platforms retain PositionInstallation.
public enum CjguiComposableUiCommandCompletionPolicy {
    | PositionInstallation
    | DocumentHistoryOwnerReceipt
}

func cjguiCommandCompletionPolicyCode(policy: CjguiComposableUiCommandCompletionPolicy): UInt32 {
    return match (policy) {
        case PositionInstallation => 0u32
        case DocumentHistoryOwnerReceipt => 1u32
    }
}

public class CjguiComposableUiCommand {
    public let id: String
    /// Kept for source compatibility. New dynamic components should use
    /// `targetReference`, which resolves after component identity allocation.
    public let targetNodeId: Int64
    public let targetReference: CjguiComposableUiNodeReference
    public let displayName: String
    public let shortcut: CjguiComposableUiShortcut
    private let shortcutDeclared: Bool
    /// Empty means no platform-menu entry; a Cangjie-owned contextual surface
    /// can still invoke the stable command id through `invokeCommand`.
    public let menuGroup: String
    /// A changed non-negative section inserts a separator within one group.
    public let menuSection: Int64
    /// These values describe the current accepted Cangjie declaration. Native
    /// menu validation is a projection and re-enters this command dispatch.
    public let isEnabled: Bool
    public let isChecked: Bool
    /// True only for a checkable command. An unchecked checkable command and a
    /// plain action are different declarations: semantics readers must not
    /// infer checkability from a checked value or from a label glyph.
    public let isCheckable: Bool
    /// Empty means global. A non-empty value must equal the currently focused
    /// Cangjie input scope, so a covered base command cannot bypass a layer.
    public let focusScopeId: String
    /// A presentation-only command (theme/appearance) remains dispatchable by
    /// its declared chord while a modal menu or palette holds focus. Business
    /// commands stay covered by the layer scope.
    public let presentationOnly: Bool
    public let completionPolicy: CjguiComposableUiCommandCompletionPolicy

    public init(id: String, targetNodeId: Int64, shortcut: CjguiComposableUiShortcut, focusScopeId!: String = "",
        presentationOnly!: Bool = false,
        completionPolicy!: CjguiComposableUiCommandCompletionPolicy = CjguiComposableUiCommandCompletionPolicy.PositionInstallation) {
        this.id = id
        this.targetNodeId = targetNodeId
        this.targetReference = CjguiComposableUiNodeReference.manual(targetNodeId)
        this.displayName = id
        this.shortcut = shortcut
        this.shortcutDeclared = true
        this.menuGroup = ""
        this.menuSection = 0
        this.isEnabled = true
        this.isChecked = false
        this.isCheckable = false
        this.focusScopeId = focusScopeId
        this.presentationOnly = presentationOnly
        this.completionPolicy = completionPolicy
    }

    /// Dynamic-component declaration. The semantic reference is resolved only
    /// in the accepted scene, so a rejected candidate cannot leave a menu or
    /// shortcut pointing at a provisional renderer node.
    public init(
        id: String,
        targetReference: CjguiComposableUiNodeReference,
        displayName: String,
        shortcut: CjguiComposableUiShortcut,
        menuGroup: String,
        menuSection: Int64,
        isEnabled: Bool,
        isChecked: Bool,
        focusScopeId!: String = "",
        presentationOnly!: Bool = false,
        isCheckable!: Bool = false,
        completionPolicy!: CjguiComposableUiCommandCompletionPolicy = CjguiComposableUiCommandCompletionPolicy.PositionInstallation
    ) {
        this.id = id
        this.targetNodeId = -1
        this.targetReference = targetReference
        this.displayName = displayName
        this.shortcut = shortcut
        this.shortcutDeclared = true
        this.menuGroup = menuGroup
        this.menuSection = menuSection
        this.isEnabled = isEnabled
        this.isChecked = isChecked
        this.isCheckable = isCheckable
        this.focusScopeId = focusScopeId
        this.presentationOnly = presentationOnly
        this.completionPolicy = completionPolicy
    }

    /// A command may deliberately appear in a menu without claiming a
    /// keyboard chord. This avoids teaching applications to reserve a dummy
    /// shortcut merely to express menu state.
    public init(
        id: String,
        targetReference: CjguiComposableUiNodeReference,
        displayName: String,
        menuGroup: String,
        menuSection: Int64,
        isEnabled: Bool,
        isChecked: Bool,
        focusScopeId!: String = "",
        presentationOnly!: Bool = false,
        isCheckable!: Bool = false,
        completionPolicy!: CjguiComposableUiCommandCompletionPolicy = CjguiComposableUiCommandCompletionPolicy.PositionInstallation
    ) {
        this.id = id
        this.targetNodeId = -1
        this.targetReference = targetReference
        this.displayName = displayName
        this.shortcut = CjguiComposableUiShortcut("")
        this.shortcutDeclared = false
        this.menuGroup = menuGroup
        this.menuSection = menuSection
        this.isEnabled = isEnabled
        this.isChecked = isChecked
        this.isCheckable = isCheckable
        this.focusScopeId = focusScopeId
        this.presentationOnly = presentationOnly
        this.completionPolicy = completionPolicy
    }

    public func hasShortcut(): Bool {
        return shortcutDeclared
    }

    /// The manual target node when this declaration names one. A scoped
    /// reference returns -1; the window resolves it only after identity
    /// allocation, so callers must not invent a node id for it.
    public func manualTargetNodeId(): Int64 {
        return targetReference.manualNodeId()
    }

    public func isValid(): Bool {
        return id.size > 0 && displayName.size > 0 && menuSection >= 0 && targetReference.isValid() && (!shortcutDeclared ||
            (shortcut.isValid() && (shortcut.usesCommand || focusScopeId.size > 0)))
    }
}

/// Command continuity binds the declaration to its resolved scene target.
/// Activation still enters the controller through the current scene node.
class CjguiComposableUiCommandOriginIdentity {
    let completionPolicy: UInt32
    let commandId: String
    let targetReferenceKey: String
    let focusScope: String
    let shortcut: String
    let shortcutDeclared: Bool
    let targetNodeId: Int64
    let targetResourceId: Int64
    let targetNodeKind: Int64
    let semanticId: String
    let semanticIncarnation: Int64
    let actionName: String
    let operationActionName: String
    let operationResourceId: Int64
    let isEnabled: Bool
    let businessOwnerRevision: Int64
    let textSessionBindingEpoch: UInt64

    init(commandId: String, targetReferenceKey: String, focusScope: String, shortcut: String,
        shortcutDeclared: Bool, target: CjguiComposableUiLayoutNode, isEnabled: Bool, businessOwnerRevision: Int64,
        textSessionBindingEpoch: UInt64, completionPolicy!: UInt32 = 0u32) {
        this.completionPolicy = completionPolicy
        this.commandId = commandId
        this.targetReferenceKey = targetReferenceKey
        this.focusScope = focusScope
        this.shortcut = shortcut
        this.shortcutDeclared = shortcutDeclared
        this.targetNodeId = target.nodeId
        this.targetResourceId = target.resourceId
        this.targetNodeKind = target.nodeKind
        this.semanticId = target.semanticId
        this.semanticIncarnation = target.semanticIncarnation
        this.actionName = target.actionName
        this.operationActionName = target.operationActionName
        this.operationResourceId = target.operationResourceId
        this.isEnabled = isEnabled
        this.businessOwnerRevision = businessOwnerRevision
        this.textSessionBindingEpoch = textSessionBindingEpoch
    }

    func sameAs(other: CjguiComposableUiCommandOriginIdentity, throughOwnerReceipt!: Bool = false,
        throughSelectionBinding!: Bool = false): Bool {
        return completionPolicy == other.completionPolicy && commandId == other.commandId &&
            targetReferenceKey == other.targetReferenceKey && focusScope == other.focusScope && shortcut == other.shortcut &&
            shortcutDeclared == other.shortcutDeclared && targetNodeId == other.targetNodeId &&
            targetResourceId == other.targetResourceId && targetNodeKind == other.targetNodeKind &&
            semanticId == other.semanticId && semanticIncarnation == other.semanticIncarnation &&
            actionName == other.actionName && operationActionName == other.operationActionName &&
            operationResourceId == other.operationResourceId && isEnabled == other.isEnabled &&
            (throughOwnerReceipt || businessOwnerRevision == other.businessOwnerRevision) &&
            (throughSelectionBinding || textSessionBindingEpoch == other.textSessionBindingEpoch)
    }

    func matchesSource(source: CjguiInternalRendererCommandSource, eventKind: UInt32,
        eventGeneration: UInt64, eventProjectionVersion: UInt64, focusedNodeId: UInt64,
        focusedResourceId: Int64, focusedNodeKind: UInt32, originToken: UInt64,
        currentBusinessOwnerRevision: Int64, currentBindingEpoch: UInt64): Bool {
        return cjguiCommandSourceContinuityMatches(source, eventKind, eventGeneration, eventProjectionVersion,
            focusedNodeId, focusedResourceId, focusedNodeKind, originToken,
            UInt64(targetNodeId), targetResourceId, UInt32(targetNodeKind), textSessionBindingEpoch,
            currentBindingEpoch, businessOwnerRevision, currentBusinessOwnerRevision)
    }
}

/// Read-only evidence passed to the ordinary command event consumer. The
/// window is the only producer; callers cannot supply it through UI APIs.
public class CjguiComposableUiCommandDispatchProof {
    public let originSerial: UInt64
    public let declarationToken: UInt64
    public let capturedScene: UInt64
    public let acceptedScene: UInt64
    public let commandId: String
    public let targetNodeId: UInt64
    public let targetResourceId: Int64
    public let targetNodeKind: UInt32
    public let ownerVersion: Int64
    init(source: CjguiInternalRendererCommandSource, acceptedScene: UInt64, commandId: String) {
        this.originSerial = source.originSerial
        this.declarationToken = source.declarationToken
        this.capturedScene = source.capturedScene
        this.acceptedScene = acceptedScene
        this.commandId = commandId
        this.targetNodeId = source.targetNodeId
        this.targetResourceId = source.targetResourceId
        this.targetNodeKind = source.targetNodeKind
        this.ownerVersion = source.ownerVersion
    }
}

class CjguiComposableUiWindowCommandBinding {
    public let declaration: CjguiComposableUiCommand
    public let originToken: UInt64
    public let identity: ?CjguiComposableUiCommandOriginIdentity
    public init(declaration: CjguiComposableUiCommand, originToken!: UInt64 = 0u64,
        identity!: ?CjguiComposableUiCommandOriginIdentity = None) {
        this.declaration = declaration
        this.originToken = originToken
        this.identity = identity
    }
}

/// Order-stable identity of one accepted command projection. Length-prefixing
/// keeps distinct fact tuples from colliding; the projection order is part of
/// the published fact because it is what the diagnostics page walks.
func cjguiCommandPublicationFingerprint(commands: ArrayList<CjguiComposableUiCommand>): String {
    let builder = StringBuilder()
    builder.append("${commands.size}|")
    for (command in commands) {
        let referenceKey = if (let Some(identity) <- command.targetReference.scopedIdentity()) {
            "scoped:${identity.canonicalKey()}"
        } else {
            "manual:${command.targetReference.manualNodeId()}"
        }
        builder.append("${command.id.size}:${command.id}")
        builder.append("${command.displayName.size}:${command.displayName}")
        builder.append("${referenceKey.size}:${referenceKey}")
        builder.append("${command.focusScopeId.size}:${command.focusScopeId}")
        builder.append("${command.menuGroup.size}:${command.menuGroup}")
        builder.append("${command.menuSection}|")
        builder.append("${if (command.isEnabled) { 1 } else { 0 }}")
        builder.append("${if (command.isChecked) { 1 } else { 0 }}")
        builder.append("${if (command.isCheckable) { 1 } else { 0 }}")
        builder.append("${if (command.presentationOnly) { 1 } else { 0 }}")
        builder.append("${if (command.hasShortcut()) { command.shortcut.encoded() } else { "" }}|")
        builder.append("${cjguiCommandCompletionPolicyCode(command.completionPolicy)};")
    }
    return builder.toString()
}

class CjguiResolvedNativeCommandDispatch {
    let target: CjguiComposableUiLayoutNode
    let proof: CjguiComposableUiCommandDispatchProof
    init(target: CjguiComposableUiLayoutNode, proof: CjguiComposableUiCommandDispatchProof) {
        this.target = target
        this.proof = proof
    }
}

func cjguiCommandSourceContinuityMatches(source: CjguiInternalRendererCommandSource,
    expectedEventKind: UInt32, eventGeneration: UInt64, eventProjectionVersion: UInt64,
    currentFocusNodeId: UInt64, currentFocusResourceId: Int64, currentFocusNodeKind: UInt32,
    expectedToken: UInt64, expectedTargetNodeId: UInt64, expectedTargetResourceId: Int64,
    expectedTargetNodeKind: UInt32, expectedBindingEpoch: UInt64, currentBindingEpoch: UInt64,
    expectedOwnerRevision: Int64, currentOwnerRevision: Int64): Bool {
    if (source.isValid != 1u32 || source.originSerial == 0u64 || source.sessionGeneration == 0u64 ||
        source.declarationToken == 0u64 || expectedToken == 0u64 ||
        source.originEventKind != expectedEventKind || source.capturedScene != eventProjectionVersion ||
        source.declarationToken != expectedToken || source.targetNodeId != expectedTargetNodeId ||
        source.targetResourceId != expectedTargetResourceId || source.targetNodeKind != expectedTargetNodeKind ||
        source.focusedNodeId != currentFocusNodeId || source.focusedResourceId != currentFocusResourceId ||
        source.focusedNodeKind != currentFocusNodeKind || source.bindingEpoch != expectedBindingEpoch ||
        expectedBindingEpoch != currentBindingEpoch || expectedOwnerRevision != currentOwnerRevision ||
        (eventGeneration != 0u64 && eventGeneration != source.sessionGeneration)) {
        return false
    }
    // Preserve -1 as the native no-body-owner sentinel. The business-owner
    // revision is checked independently above because it has a different owner.
    return source.ownerVersion >= -1
}

/// Explicit source of a context-menu command declaration. A window-command
/// reference is revalidated against the live command bindings before and
/// during invocation. A request-local command exists only for the frozen
/// request and keeps the original API contract. The caller chooses the
/// source; a failed binding lookup never downgrades one to the other.
public enum CjguiContextMenuCommandSource {
    | RequestLocal
    | WindowCommand
}

func cjguiContextMenuCommandSourceCode(source: CjguiContextMenuCommandSource): String {
    return match (source) {
        case RequestLocal => "request_local"
        case WindowCommand => "window_command"
    }
}

class CjguiContextMenuDeclaredCommand {
    let command: CjguiComposableUiCommand
    let source: CjguiContextMenuCommandSource
    let returnRowId: Int64

    init(command: CjguiComposableUiCommand, source: CjguiContextMenuCommandSource, returnRowId!: Int64 = -1) {
        this.command = command
        this.source = source
        this.returnRowId = returnRowId
    }
}
