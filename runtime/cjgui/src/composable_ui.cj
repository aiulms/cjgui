package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*

// Experimental composable UI value model.  It is deliberately platform free:
// consumers describe components, visual style, resource/action relationships,
// and tree structure in Cangjie; this file resolves the one canonical layout
// that rendering, hit testing, focus and accessibility later consume.

public let CJGUI_COMPOSABLE_UI_VERTICAL: Int64 = 1

public let CJGUI_COMPOSABLE_UI_HORIZONTAL: Int64 = 2

public let CJGUI_COMPOSABLE_UI_TEXT: Int64 = 3

public let CJGUI_COMPOSABLE_UI_BUTTON: Int64 = 4

public let CJGUI_COMPOSABLE_UI_TEXT_INPUT: Int64 = 5

public let CJGUI_COMPOSABLE_UI_INTEGER_INPUT: Int64 = 6

public let CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT: Int64 = 7

public let CJGUI_COMPOSABLE_UI_SCROLL_AREA: Int64 = 8

public let CJGUI_COMPOSABLE_UI_IMAGE: Int64 = 9

/// A bounded plain-text editor. The document remains Cangjie-owned; native
/// code receives only its currently rendered value and returns input intent.
public let CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT: Int64 = 10

/// A layer host is a Cangjie-only composition boundary. Native sees the
/// resolved children in ordinary z order and never receives a menu/dialog
/// product type or application command branch.
public let CJGUI_COMPOSABLE_UI_LAYER_HOST: Int64 = 11

/// A transparent-to-business input shield used below a modal layer. It has a
/// generic visual `LAYER_OUTSIDE` intent and cannot be focusable.
public let CJGUI_COMPOSABLE_UI_LAYER_BACKDROP: Int64 = 12

/// A split handle is the only input node used by the public split-view
/// composition helper. The split container itself remains an ordinary
/// horizontal/vertical layout node; capture targets the handle identity.
public let CJGUI_COMPOSABLE_UI_SPLIT_HANDLE: Int64 = 13

/// A scalar slider is a value projection. Its owner remains the consumer's
/// domain; the framework only normalizes pointer/keyboard geometry.
public let CJGUI_COMPOSABLE_UI_SLIDER: Int64 = 14

/// A bounded public vector component. Its immutable Geometry value remains
/// Cangjie-owned; native receives only the existing copied scene projection.
public let CJGUI_COMPOSABLE_UI_VECTOR_GRAPHIC: Int64 = 15

/// A bounded public tab container: one title row plus 2-3 pages, exactly ONE of
/// which is the active page laid out, hit-tested, measured and drawn. A hidden
/// page keeps its stable identity and its own view state without taking part in
/// the active scene, so hiding is never deletion and never a business write.
public let CJGUI_COMPOSABLE_UI_TABS: Int64 = 16

/// One tab TITLE inside a tab container's title row. Its stable identity comes
/// from the container's scope, and activating it is the ordinary view intent
/// shared by pointer and keyboard.
public let CJGUI_COMPOSABLE_UI_TAB_TITLE: Int64 = 17

/// One Cangjie-owned component declaration.  `resourceId` and `actionName`
/// form a common-operation semantic relation; neither is interpreted by this
/// framework as a business command.
public class CjguiComposableUiNode {
    public var nodeId: Int64
    public let semanticId: String
    public let nodeKind: Int64
    public let label: String
    public var value: String
    public let actionName: String
    public let resourceId: Int64
    /// An application-declared domain field. It is absent for purely visual
    /// nodes and controls that invoke an action without editing a field.
    public let fieldId: String
    /// The externally discoverable business action, intentionally separate
    /// from the controller-local UI branch name.
    public let operationActionName: String
    /// The business resource targeted by the declared field/action. It may
    /// differ from `resourceId` when a controller uses a stable local field
    /// slot while editing the currently selected business record.
    public let operationResourceId: Int64
    /// Explicit state role for a projected field value. It is never inferred
    /// from semantic/control names: normal editors declare `draft`, summaries
    /// declare `applied`, and unrelated visual text leaves it empty.
    public let displayValueRole: String
    /// A package-local raster path used only by the generic image component.
    /// The native side copies it, decodes it into a private Metal texture and
    /// never returns an NSImage/texture handle across this boundary.
    public let imageResourcePath: String
    /// Stable Cangjie-owned identity for a local raster resource. It is not a
    /// native handle: incrementing `imageResourceVersion` explicitly replaces
    /// same-path content without inventing a new business object.
    public let imageResourceId: String
    public let imageResourceVersion: Int64
    /// Immutable binary offer retained by an in-memory image projection.
    /// The native side receives a bounded copy only while staging the scene.
    public let imageTransferOffer: ?CjguiSharedOperationTransferOffer
    public let imageContentMode: Int64
    public let style: CjguiComposableUiStyle
    /// Optional presentation style runs for this node. Empty means "use the
    /// single `style` exactly as before", so no existing consumer changes.
    public let textStyleRuns: Array<CjguiComposableUiTextStyleRun>
    /// Paint-only state declarations live with the Cangjie component. Native
    /// receives only the resolved style of one accepted scene generation.
    public let interactionStyle: CjguiComposableUiInteractionStyle
    /// The application owns only selected/checked data. Hover, pressed,
    /// focus and disabled are derived by the framework at projection time.
    public let ownerInteractionState: Int64
    /// Optional semantic override for a component whose paint kind is only a
    /// layout wrapper (notably a tree row). Tree builders set these before the
    /// candidate snapshot; the accepted layout copies them as value facts.
    public var semanticRole: Int64
    public var semanticLabel: String
    /// Auxiliary explanation; never an editable value. macOS AX help transport is experimental.
    public var semanticHelp: String
    public var semanticSelected: Bool
    public var semanticExpandable: Bool
    public var semanticExpanded: Bool
    public var semanticLevel: Int64
    public var semanticKey: String
    public var semanticParentKey: String
    /// Explicit owner generation for same-address business rebinding where
    /// resource/action/field scalars do not change.
    public var semanticIncarnation: Int64
    /// Enabled controls can receive UI intents. Read-only applies only to
    /// editable field kinds and is distinct from invisible/absent nodes.
    public let isEnabled: Bool
    public let isReadOnly: Bool
    /// Multi-line editors navigate by Tab by default. Applications that need
    /// literal indentation opt in explicitly for that individual editor.
    public let tabInsertsText: Bool
    /// Pointer-control metadata is declarative and copied into the resolved
    /// scene. It contains no capture/session state and no business value
    /// owner; consumers route updates through their existing owner path.
    public let pointerControlRole: String
    public let pointerControlAxis: Int64
    public let pointerControlMinimum: Int64
    public let pointerControlMaximum: Int64
    public let pointerControlStep: Int64
    public let pointerControlHandleThickness: Int64
    public let pointerControlFirstSize: Int64
    public let pointerControlSecondMinimum: Int64
    public var scrollOffset: Int64
    /// The public vertical viewport a `SCROLL` area shares with its author. It
    /// is an ordinary Cangjie object with no native handle, and `None` keeps the
    /// plain value-based scroll area unchanged.
    public let scrollViewport: ?CjguiComposableUiScrollViewport
    /// The shared view state of a generated split instance, kept for the same
    /// reason as the viewport: the framework's single size rule updates it.
    public let splitState: ?CjguiComposableUiSplitState
    /// The tab container's shared view state, when this node IS a tab container.
    public let tabsState: ?CjguiComposableUiTabsState
    /// The stable page key when this node is one PAGE of a tab container (empty
    /// otherwise). A hidden page keeps its key, so its identity and its own view
    /// state can be restored without being part of the active scene.
    public let tabsPageKey: String
    /// True when this page is the container's ACTIVE page in the declared tree.
    /// The layout only measures, hit-tests and draws active pages.
    public let tabsPageActive: Bool
    /// Height of the title row of a tab container, in logical points.
    public let tabsTitleHeight: Int64
    // Virtual-list metadata stays wholly in the Cangjie layout layer. The
    // renderer sees only rows materialized for the current range, never this
    // source or a logical collection's full contents.
    private let virtualListSourceValue: ?CjguiComposableUiVirtualListSource
    private let variableHeightListSourceValue: ?CjguiComposableUiVariableHeightListSource
    private let virtualListStateValue: ?CjguiComposableUiVirtualListState
    private let virtualListContentNodeIdValue: Int64
    private let virtualListRowHeightValue: Int64
    private let virtualListRowGapValue: Int64
    private let virtualListOverscanValue: Int64
    private let virtualContentHeightValue: Int64
    private let virtualVerticalOriginValue: Int64
    // Current materialization facts only; rows are rebuilt from their live source.
    private var variableRowKeyValue: String = ""
    private var variableRowTitleValue: String = ""
    private var variableRowRevisionValue: Int64 = -1
    private var variableRowOffsetValue: Int64 = -1
    // Layer metadata remains entirely in Cangjie. `layerId` is a stable
    // identity, while `layerKind` is a descriptive projection value rather
    // than a native menu/dialog switch.
    private let layerIdValue: String
    private let layerKindValue: String
    private let layerOwnerSemanticIdValue: String
    private let layerAnchorSemanticIdValue: String
    private var layerAnchorNodeIdValue: Int64
    private let layerAnchorAtPointValue: Bool
    private let layerAnchorPointXValue: Int64
    private let layerAnchorPointYValue: Int64
    private let layerAnchorReferenceValue: ?CjguiComposableUiNodeReference
    private let layerIsModalValue: Bool
    private var layerInitialFocusNodeIdValue: Int64
    private let layerInitialFocusReferenceValue: ?CjguiComposableUiNodeReference
    // A component instance may establish an ordinary Cangjie focus domain
    // without pretending to be a native menu or modal layer.
    private let explicitInputScopeIdValue: String
    /// Optional, caller-owned revision for an entire stable layout region.
    /// An empty value uses the engine's complete structural signature. A
    /// non-empty value is an explicit contract that it changes whenever any
    /// descendant layout, semantic, clip or input output could change.
    private let layoutReuseKeyValue: String
    /// Optional shared layout role. Missing keeps the legacy vertical/horizontal
    /// solve; the value is declaration metadata only.
    public let layoutSpec: ?CjguiComposableUiLayoutSpec
    // Scoped declarations are resolved by the owning window's candidate
    // registry. Manual nodes keep this empty and retain their public numeric
    // identity exactly as before.
    private let scopedIdentityValue: ?CjguiComposableUiIdentity
    private var layoutHeightOverrideValue: Int64
    private let childNodes: ArrayList<CjguiComposableUiNode>

    public init(nodeId: Int64, semanticId: String, nodeKind: Int64, label: String, value: String, actionName: String,
        resourceId: Int64, style: CjguiComposableUiStyle, scrollOffset!: Int64 = 0,
        scrollViewport!: ?CjguiComposableUiScrollViewport = None, splitState!: ?CjguiComposableUiSplitState = None,
        enabled!: Bool = true, tabsState!: ?CjguiComposableUiTabsState = None, tabsPageKey!: String = "",
        tabsPageActive!: Bool = false, tabsTitleHeight!: Int64 = 0,
        textStyleRuns!: Array<CjguiComposableUiTextStyleRun> = Array<CjguiComposableUiTextStyleRun>(),
        readOnly!: Bool = false, fieldId!: String = "", operationActionName!: String = "",
        operationResourceId!: Int64 = -1, displayValueRole!: String = "", imageResourcePath!: String = "",
        imageResourceId!: String = "", imageResourceVersion!: Int64 = 0, imageContentMode!: Int64 = 1,
        imageTransferOffer!: ?CjguiSharedOperationTransferOffer = None,
        tabInsertsText!: Bool = false, virtualListSource!: ?CjguiComposableUiVirtualListSource = None,
        variableHeightListSource!: ?CjguiComposableUiVariableHeightListSource = None,
        virtualListState!: ?CjguiComposableUiVirtualListState = None, virtualListContentNodeId!: Int64 = -1,
        virtualListRowHeight!: Int64 = 0, virtualListRowGap!: Int64 = 0, virtualListOverscan!: Int64 = 0,
        virtualContentHeight!: Int64 = 0, virtualVerticalOrigin!: Int64 = 0, layerId!: String = "",
        layerKind!: String = "", layerOwnerSemanticId!: String = "", layerAnchorSemanticId!: String = "",
        layerAnchorNodeId!: Int64 = -1, layerAnchorReference!: ?CjguiComposableUiNodeReference = None,
        layerAnchorAtPoint!: Bool = false, layerAnchorPointX!: Int64 = 0, layerAnchorPointY!: Int64 = 0,
        layerIsModal!: Bool = false, layerInitialFocusNodeId!: Int64 = -1,
        layerInitialFocusReference!: ?CjguiComposableUiNodeReference = None, layoutHeightOverride!: Int64 = 0,
        inputScopeId!: String = "", layoutReuseKey!: String = "",
        layoutSpec!: ?CjguiComposableUiLayoutSpec = None, pointerControlRole!: String = "",
        pointerControlAxis!: Int64 = CjguiComposableUiSplitAxis.HORIZONTAL, pointerControlMinimum!: Int64 = 0,
        pointerControlMaximum!: Int64 = 0, pointerControlStep!: Int64 = 1, pointerControlHandleThickness!: Int64 = 8,
        pointerControlFirstSize!: Int64 = 0, pointerControlSecondMinimum!: Int64 = 0,
        interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE,
        semanticRole!: Int64 = CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO,
        semanticLabel!: String = "", semanticHelp!: String = "",
        semanticSelected!: Bool = false, semanticExpandable!: Bool = false, semanticExpanded!: Bool = false,
        semanticLevel!: Int64 = 0, semanticKey!: String = "", semanticParentKey!: String = "",
        semanticIncarnation!: Int64 = 0,
        identity!: ?CjguiComposableUiIdentity = None) {
        this.nodeId = nodeId
        this.semanticId = semanticId
        this.nodeKind = nodeKind
        this.label = label
        this.value = value
        this.actionName = actionName
        this.resourceId = resourceId
        this.fieldId = fieldId
        this.operationActionName = operationActionName
        this.operationResourceId = operationResourceId
        this.displayValueRole = displayValueRole
        this.imageResourcePath = imageResourcePath
        this.imageResourceId = if (imageResourceId.size > 0) {
            imageResourceId
        } else {
            imageResourcePath
        }
        this.imageResourceVersion = if (imageResourceVersion < 0) {
            0
        } else {
            imageResourceVersion
        }
        this.imageTransferOffer = imageTransferOffer
        this.imageContentMode = if (imageContentMode == 2) {
            2
        } else {
            1
        }
        this.style = style
        this.textStyleRuns = textStyleRuns
        this.interactionStyle = interactionStyle
        this.ownerInteractionState = CjguiComposableUiInteractionState.ownerBits(ownerInteractionState)
        this.semanticRole = semanticRole
        this.semanticLabel = semanticLabel
        this.semanticHelp = semanticHelp
        this.semanticSelected = semanticSelected
        this.semanticExpandable = semanticExpandable
        this.semanticExpanded = semanticExpanded
        this.semanticLevel = semanticLevel
        this.semanticKey = semanticKey
        this.semanticParentKey = semanticParentKey
        this.semanticIncarnation = semanticIncarnation
        this.scrollOffset = if (scrollOffset < 0) {
            0
        } else {
            scrollOffset
        }
        this.scrollViewport = scrollViewport
        this.splitState = splitState
        this.tabsState = tabsState
        this.tabsPageKey = tabsPageKey
        this.tabsPageActive = tabsPageActive
        this.tabsTitleHeight = if (tabsTitleHeight > 0) {
            tabsTitleHeight
        } else {
            0
        }
        this.isEnabled = enabled
        this.isReadOnly = readOnly && (nodeKind == CJGUI_COMPOSABLE_UI_TEXT ||
            nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        this.tabInsertsText = tabInsertsText && nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        this.pointerControlRole = pointerControlRole
        this.pointerControlAxis = if (pointerControlAxis == CjguiComposableUiSplitAxis.VERTICAL) {
            CjguiComposableUiSplitAxis.VERTICAL
        } else {
            CjguiComposableUiSplitAxis.HORIZONTAL
        }
        this.pointerControlMinimum = pointerControlMinimum
        this.pointerControlMaximum = pointerControlMaximum
        this.pointerControlStep = if (pointerControlStep > 0) {
            pointerControlStep
        } else {
            1
        }
        this.pointerControlHandleThickness = if (pointerControlHandleThickness > 0) {
            pointerControlHandleThickness
        } else {
            1
        }
        this.pointerControlFirstSize = if (pointerControlFirstSize > 0) {
            pointerControlFirstSize
        } else {
            0
        }
        this.pointerControlSecondMinimum = if (pointerControlSecondMinimum > 0) {
            pointerControlSecondMinimum
        } else {
            0
        }
        this.virtualListSourceValue = if (nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            virtualListSource
        } else {
            None
        }
        this.variableHeightListSourceValue = if (nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            variableHeightListSource
        } else {
            None
        }
        this.virtualListStateValue = if (nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            virtualListState
        } else {
            None
        }
        this.virtualListContentNodeIdValue = virtualListContentNodeId
        this.virtualListRowHeightValue = if (virtualListRowHeight > 0) {
            virtualListRowHeight
        } else {
            1
        }
        this.virtualListRowGapValue = if (virtualListRowGap > 0) {
            virtualListRowGap
        } else {
            0
        }
        this.virtualListOverscanValue = if (virtualListOverscan > 0) {
            virtualListOverscan
        } else {
            0
        }
        this.virtualContentHeightValue = if (virtualContentHeight > 0) {
            virtualContentHeight
        } else {
            0
        }
        this.virtualVerticalOriginValue = if (virtualVerticalOrigin > 0) {
            virtualVerticalOrigin
        } else {
            0
        }
        this.layerIdValue = layerId
        // An inline layer takes focus with its accepted tree. Its parent still
        // lays it out as ordinary content and the surrounding window stays usable.
        this.layerKindValue = if (layerKind == "menu" || layerKind == "popup" || layerKind == "dialog" ||
            layerKind == "inline") {
            layerKind
        } else {
            ""
        }
        this.layerOwnerSemanticIdValue = layerOwnerSemanticId
        this.layerAnchorSemanticIdValue = layerAnchorSemanticId
        this.layerAnchorNodeIdValue = layerAnchorNodeId
        this.layerAnchorAtPointValue = layerAnchorAtPoint
        this.layerAnchorPointXValue = layerAnchorPointX
        this.layerAnchorPointYValue = layerAnchorPointY
        this.layerAnchorReferenceValue = layerAnchorReference
        this.layerIsModalValue = layerIsModal && this.layerKindValue == "dialog"
        this.layerInitialFocusNodeIdValue = layerInitialFocusNodeId
        this.layerInitialFocusReferenceValue = layerInitialFocusReference
        this.explicitInputScopeIdValue = inputScopeId
        this.layoutReuseKeyValue = layoutReuseKey
        this.layoutSpec = layoutSpec
        this.scopedIdentityValue = identity
        this.layoutHeightOverrideValue = if (layoutHeightOverride > 0) {
            layoutHeightOverride
        } else {
            0
        }
        this.childNodes = ArrayList<CjguiComposableUiNode>()
    }
    public func add(child: CjguiComposableUiNode) {
        childNodes.add(child)
    }
    public func children(): ArrayList<CjguiComposableUiNode> {
        return ArrayList<CjguiComposableUiNode>(childNodes)
    }
    /// Package consumers normally compose by `add`; the layout engine alone
    /// replaces a virtual list's transient materialized child range.
    func replaceChildren(children: ArrayList<CjguiComposableUiNode>) {
        childNodes.clear()
        childNodes.add(all: children)
    }
    var preparedLayoutInputs: ?CjguiPreparedLayoutInputs = None
    var preparedIdentityResolved: Bool = false
    func layoutVirtualListSource(): ?CjguiComposableUiVirtualListSource {
        if (let Some(inputs) <- preparedLayoutInputs) { return inputs.fixedSource }
        return virtualListSourceValue
    }
    func layoutVariableHeightListSource(): ?CjguiComposableUiVariableHeightListSource {
        if (let Some(inputs) <- preparedLayoutInputs) { return inputs.variableSource }
        return variableHeightListSourceValue
    }
    func layoutVirtualListState(): ?CjguiComposableUiVirtualListState {
        if (let Some(inputs) <- preparedLayoutInputs) { return inputs.workingState }
        return virtualListStateValue
    }
    func layoutSplitFirstSize(): Int64 {
        if (let Some(inputs) <- preparedLayoutInputs) { return inputs.splitFirst }
        return if (let Some(state) <- splitState) { state.firstSize() } else { splitFirstSize() }
    }
    func layoutTabsActiveKey(): String {
        if (let Some(inputs) <- preparedLayoutInputs) { return inputs.tabsKey }
        return if (let Some(state) <- tabsState) { state.activeKey() } else { "" }
    }
    func layoutViewportOffset(fallback: Int64): Int64 {
        return if (let Some(inputs) <- preparedLayoutInputs) { inputs.viewportOffset } else { fallback }
    }
    func preparedLayoutInputsMatch(admittedViewportOrigins!: ArrayList<CjguiStaticLayoutViewportBasis> = ArrayList()): Bool {
        if (let Some(inputs) <- preparedLayoutInputs) {
            if (!inputs.matches(admittedViewportOrigins)) { return false }
        }
        for (child in childNodes) {
            if (!child.preparedLayoutInputsMatch(admittedViewportOrigins: admittedViewportOrigins)) { return false }
        }
        return true
    }
    func acceptPreparedLayoutInputs(): Unit {
        if (let Some(inputs) <- preparedLayoutInputs) { inputs.accept() }
        // Candidate-only rows/bases/pins are not a second accepted cache.
        preparedLayoutInputs = None
        preparedIdentityResolved = false
        for (child in childNodes) { child.acceptPreparedLayoutInputs() }
    }
    func virtualListSource(): ?CjguiComposableUiVirtualListSource {
        return virtualListSourceValue
    }
    func variableHeightListSource(): ?CjguiComposableUiVariableHeightListSource {
        return variableHeightListSourceValue
    }
    func virtualListState(): ?CjguiComposableUiVirtualListState {
        return virtualListStateValue
    }
    func layoutListContentId(): Int64 {
        if (let Some(inputs) <- preparedLayoutInputs) {
            if (let Some(data) <- inputs.list) { return data.contentId }
        }
        return virtualListContentNodeIdValue
    }
    func virtualListContentNodeId(): Int64 {
        return virtualListContentNodeIdValue
    }
    func virtualListRowHeight(): Int64 {
        return virtualListRowHeightValue
    }
    func virtualListRowGap(): Int64 {
        return virtualListRowGapValue
    }
    func virtualListOverscan(): Int64 {
        return virtualListOverscanValue
    }
    func virtualContentHeight(): Int64 {
        return virtualContentHeightValue
    }
    func markVariableRow(key: String, title: String, revision: Int64): Unit {
        variableRowKeyValue = key; variableRowTitleValue = title; variableRowRevisionValue = revision
    }
    func variableRowKey(): String { return variableRowKeyValue }
    func variableRowTitle(): String { return variableRowTitleValue }
    func variableRowRevision(): Int64 { return variableRowRevisionValue }
    func setVariableRowOffset(offset: Int64): Unit { variableRowOffsetValue = offset }
    func variableRowOffset(): Int64 { return variableRowOffsetValue }

    func virtualVerticalOrigin(): Int64 {
        return virtualVerticalOriginValue
    }
    public func layerId(): String {
        return layerIdValue
    }
    public func layerKind(): String {
        return layerKindValue
    }
    public func layerOwnerSemanticId(): String {
        return layerOwnerSemanticIdValue
    }
    public func layerAnchorSemanticId(): String {
        return layerAnchorSemanticIdValue
    }
    public func layerAnchorNodeId(): Int64 {
        return layerAnchorNodeIdValue
    }
    public func layerAnchorAtPoint(): Bool {
        return layerAnchorAtPointValue
    }
    public func layerAnchorPointX(): Int64 {
        return layerAnchorPointXValue
    }
    public func layerAnchorPointY(): Int64 {
        return layerAnchorPointYValue
    }
    func layerAnchorReference(): ?CjguiComposableUiNodeReference {
        return layerAnchorReferenceValue
    }
    func resolveLayerAnchorNodeId(nodeId: Int64): Unit {
        layerAnchorNodeIdValue = nodeId
    }
    public func layerIsModal(): Bool {
        return layerIsModalValue
    }
    public func layerInitialFocusNodeId(): Int64 {
        return layerInitialFocusNodeIdValue
    }
    func layerInitialFocusReference(): ?CjguiComposableUiNodeReference {
        return layerInitialFocusReferenceValue
    }
    func resolveLayerInitialFocusNodeId(nodeId: Int64): Unit {
        layerInitialFocusNodeIdValue = nodeId
    }
    public func explicitInputScopeId(): String {
        return explicitInputScopeIdValue
    }
    public func isSplitView(): Bool {
        return pointerControlRole == "split_view"
    }
    /// Whether this node is the container of a public tab component.
    public func isTabsContainer(): Bool {
        return nodeKind == CJGUI_COMPOSABLE_UI_TABS
    }
    /// Whether this node is one PAGE of a tab container.
    public func isTabPage(): Bool {
        return tabsPageKey.size > 0
    }
    /// Whether this node is a tab TITLE.
    public func isTabTitle(): Bool {
        return nodeKind == CJGUI_COMPOSABLE_UI_TAB_TITLE
    }
    func scopedIdentity(): ?CjguiComposableUiIdentity {
        return scopedIdentityValue
    }
    func hasUnresolvedScopedIdentity(): Bool {
        if (let Some(_) <- scopedIdentityValue) {
            return nodeId < 0
        }
        return false
    }
    public func splitAxis(): Int64 {
        return pointerControlAxis
    }
    public func splitFirstSize(): Int64 {
        return pointerControlFirstSize
    }
    public func splitMinFirst(): Int64 {
        return pointerControlMinimum
    }
    public func splitMinSecond(): Int64 {
        return pointerControlSecondMinimum
    }
    public func splitHandleThickness(): Int64 {
        return pointerControlHandleThickness
    }
    /// Experimental opt-in for a bounded derived layout cache. It is never a
    /// domain revision owner and does not permit object-identity reuse.
    public func layoutReuseKey(): String {
        return layoutReuseKeyValue
    }
    public func layoutMode(): Int64 {
        if (let Some(spec) <- layoutSpec) {
            return spec.mode
        }
        return CJGUI_COMPOSABLE_UI_LAYOUT_NORMAL
    }
    public func layoutIssue(): String {
        if (let Some(spec) <- layoutSpec) {
            return spec.issue()
        }
        return ""
    }
    public func layoutRowGap(): Int64 {
        if (let Some(spec) <- layoutSpec) {
            return spec.rowGap
        }
        return 0
    }
    func layoutHeightOverride(): Int64 {
        return layoutHeightOverrideValue
    }
    /// Layout-only constraint installed by a virtual list after a source has
    /// built its ordinary row. It preserves the row's subtree and semantics.
    func forceLayoutHeight(height: Int64): Unit {
        layoutHeightOverrideValue = if (height > 0) {
            height
        } else {
            1
        }
    }

    /// A window accepts its own snapshot of a caller declaration. Identity
    /// resolution may write transient numeric IDs and virtual layout replaces
    /// visible children; retaining the caller's object would let another
    /// window rewrite an already-accepted public projection. Sources and
    /// their domain-owned list state remain references, while transient
    /// materialised rows are rebuilt only for this candidate.
    func cloneForWindowCandidate(includeChildren!: Bool = true,
        virtualContentHeightOverride!: Int64 = -1, virtualVerticalOriginOverride!: Int64 = -1,
        preservePreparedLayout!: Bool = false,
        identityPrefix!: ?CjguiComposableUiIdentityScope = None): CjguiComposableUiNode {
        // A region-qualified mount re-bases every scoped identity it
        // materialises; the caller's declaration and the handwritten tree keep
        // their own scopes unchanged.
        let clonedIdentity = match ((identityPrefix, scopedIdentityValue)) {
            case (Some(prefix), Some(identity)) => Some(identity.rebased(prefix))
            case _ => scopedIdentityValue
        }
        let cloned = CjguiComposableUiNode(nodeId, semanticId, nodeKind, label, value, actionName, resourceId,
            if (preservePreparedLayout && preparedLayoutInputs.isSome()) { preparedLayoutInputs.getOrThrow().frozenStyle } else { style },
            // The window snapshots the declaration; presentation runs are part of
            // the declaration and must survive the snapshot, otherwise every
            // accepted node silently loses its inline styles.
            // Runs are immutable values but the Array storage is mutable.
            // Copy that storage once into this window's private declaration.
            textStyleRuns: Array<CjguiComposableUiTextStyleRun>(textStyleRuns.size,
                { index => textStyleRuns[index] }), scrollOffset: scrollOffset, scrollViewport: scrollViewport,
            splitState: splitState, tabsState: tabsState, tabsPageKey: tabsPageKey, tabsPageActive: tabsPageActive,
            tabsTitleHeight: tabsTitleHeight, enabled: isEnabled, readOnly: isReadOnly, fieldId: fieldId,
            operationActionName: operationActionName, operationResourceId: operationResourceId,
            displayValueRole: displayValueRole, imageResourcePath: imageResourcePath, imageResourceId: imageResourceId,
            imageResourceVersion: imageResourceVersion, imageContentMode: imageContentMode,
            imageTransferOffer: imageTransferOffer,
            tabInsertsText: tabInsertsText, virtualListSource: virtualListSourceValue,
            variableHeightListSource: variableHeightListSourceValue, virtualListState: virtualListStateValue,
            virtualListContentNodeId: virtualListContentNodeIdValue, virtualListRowHeight: virtualListRowHeightValue,
            virtualListRowGap: virtualListRowGapValue, virtualListOverscan: virtualListOverscanValue,
            virtualContentHeight: if (virtualContentHeightOverride >= 0) { virtualContentHeightOverride } else { virtualContentHeightValue },
            virtualVerticalOrigin: if (virtualVerticalOriginOverride >= 0) { virtualVerticalOriginOverride } else { virtualVerticalOriginValue },
            layerId: layerIdValue, layerKind: layerKindValue, layerOwnerSemanticId: layerOwnerSemanticIdValue,
            layerAnchorSemanticId: layerAnchorSemanticIdValue, layerAnchorNodeId: layerAnchorNodeIdValue,
            layerAnchorAtPoint: layerAnchorAtPointValue, layerAnchorPointX: layerAnchorPointXValue,
            layerAnchorPointY: layerAnchorPointYValue,
            layerAnchorReference: layerAnchorReferenceValue, layerIsModal: layerIsModalValue,
            layerInitialFocusNodeId: layerInitialFocusNodeIdValue,
            layerInitialFocusReference: layerInitialFocusReferenceValue, layoutHeightOverride: layoutHeightOverrideValue,
            inputScopeId: explicitInputScopeIdValue, layoutReuseKey: layoutReuseKeyValue,
            pointerControlRole: pointerControlRole, pointerControlAxis: pointerControlAxis,
            pointerControlMinimum: pointerControlMinimum, pointerControlMaximum: pointerControlMaximum,
            pointerControlStep: pointerControlStep, pointerControlHandleThickness: pointerControlHandleThickness,
            pointerControlFirstSize: pointerControlFirstSize, pointerControlSecondMinimum: pointerControlSecondMinimum,
            interactionStyle: interactionStyle, ownerInteractionState: ownerInteractionState,
            semanticRole: semanticRole, semanticLabel: semanticLabel, semanticHelp: semanticHelp, semanticSelected: semanticSelected,
            semanticExpandable: semanticExpandable,
            semanticExpanded: semanticExpanded, semanticLevel: semanticLevel, semanticKey: semanticKey,
            semanticParentKey: semanticParentKey, semanticIncarnation: semanticIncarnation,
            layoutSpec: layoutSpec, identity: clonedIdentity)
        if (preservePreparedLayout) {
            if (let Some(inputs) <- preparedLayoutInputs) { cloned.preparedLayoutInputs = Some(inputs.copyForPass()) }
            cloned.preparedIdentityResolved = preparedIdentityResolved
        }
        cloned.markVariableRow(variableRowKeyValue, variableRowTitleValue, variableRowRevisionValue)
        cloned.setVariableRowOffset(variableRowOffsetValue)
        var ownsVirtualChildren = false
        if (let Some(_) <- virtualListSourceValue) {
            ownsVirtualChildren = true
        }
        if (let Some(_) <- variableHeightListSourceValue) {
            ownsVirtualChildren = true
        }
        if (includeChildren && !ownsVirtualChildren) {
            for (child in childNodes) {
                cloned.add(child.cloneForWindowCandidate(preservePreparedLayout: preservePreparedLayout,
                    identityPrefix: identityPrefix))
            }
        } else if (includeChildren && variableHeightListSourceValue.isSome() && childNodes.size == 1 &&
            childNodes[0].nodeId == virtualListContentNodeIdValue &&
            childNodes[0].nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL) {
            // Preserve the declared content identity and input metadata, but
            // never copy previously materialized rows into a new candidate.
            cloned.add(childNodes[0].cloneForWindowCandidate(includeChildren: false,
                preservePreparedLayout: preservePreparedLayout, identityPrefix: identityPrefix))
        }
        return cloned
    }
}

/// A safe multi-action composite. Its row and each child button receive local
/// scoped identity, so repeating the same action component under sibling
/// scopes neither overwrites input routing nor reserves numeric ID ranges.
public func cjguiComposableScopedActionRow(scope: CjguiComposableUiIdentityScope, semanticId: String,
    items: ArrayList<CjguiComposableUiActionItem>, style: CjguiComposableUiStyle): CjguiComposableUiNode {
    let row = CjguiComposableUiNode(-1, semanticId, CJGUI_COMPOSABLE_UI_HORIZONTAL, "", "", "", -1, style,
        identity: scope.local("row"))
    let itemScope = scope.child("item")
    for (item in items) {
        let itemSemanticId = if (item.semanticId.size > 0) {
            item.semanticId
        } else {
            "${semanticId}-${item.localKey}"
        }
        row.add(
            CjguiComposableUiNode(-1, itemSemanticId, CJGUI_COMPOSABLE_UI_BUTTON, item.label, item.label,
                item.actionName, item.resourceId, item.style, enabled: item.isEnabled,
                operationActionName: item.operationActionName, operationResourceId: item.operationResourceId,
                identity: itemScope.local(item.localKey)))
    }
    return row
}

/// Compose a slider leaf. The value is deliberately supplied by the consumer
/// on every declaration; this helper retains no mutable slider value.
public func cjguiComposableSlider(nodeId: Int64, semanticId: String, value: Int64, minimum: Int64, maximum: Int64,
    step: Int64, style: CjguiComposableUiStyle, operationActionName!: String = "SET_SLIDER_VALUE",
    operationResourceId!: Int64 = -1,
    interactionStyle!: CjguiComposableUiInteractionStyle = cjguiComposableSliderInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE,
    enabled!: Bool = true, fieldId!: String = "", resourceId!: Int64 = -1,
    appearance!: CjguiComposableUiSliderAppearance = CjguiComposableUiSliderAppearance()): CjguiComposableUiNode {
    let upper = if (maximum >= minimum) {
        maximum
    } else {
        minimum
    }
    let safeValue = CjguiComposableUiSliderGeometry.clampValue(value, minimum, upper)
    let slider = CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SLIDER, semanticId, safeValue.toString(),
        "SLIDER_VALUE", if (resourceId >= 0) { resourceId } else { operationResourceId }, style,
        enabled: enabled, fieldId: fieldId, operationActionName: operationActionName,
        operationResourceId: operationResourceId, pointerControlRole: "slider", pointerControlMinimum: minimum,
        pointerControlMaximum: upper, pointerControlHandleThickness: appearance.thumbDiameter,
        pointerControlStep: if (step > 0) {
            step
        } else {
            1
        }, interactionStyle: interactionStyle, ownerInteractionState: ownerInteractionState)
    cjguiAddSliderPaint(slider, appearance)
    return slider
}

public func cjguiComposableText(nodeId: Int64, semanticId: String, value: String, style: CjguiComposableUiStyle,
    resourceId!: Int64 = -1, fieldId!: String = "", displayValueRole!: String = "", operationResourceId!: Int64 = -1,
    operationActionName!: String = "", interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE,
    identity!: ?CjguiComposableUiIdentity = None,
    textStyleRuns!: Array<CjguiComposableUiTextStyleRun> = Array<CjguiComposableUiTextStyleRun>(),
    readOnly!: Bool = false): CjguiComposableUiNode {
    // 没有声明高度的文本节点在不同平台上会得到 0 高（鸿蒙实测：文字不可见）；这里给一条
    // 按字号推导的最小高度，显式 fixedHeight/minHeight/idealHeight 仍然优先。这样
    // `cjguiComposableText(...)` 的最简用法在所有后端都可见，应用不必记住这条差异。
    let visibleStyle = if (style.fixedHeight <= 0 && style.minHeight <= 0 && style.idealHeight <= 0) {
        cjguiComposableUiStyleWithMinHeight(style, if (Int64(style.fontSize * 1.3) + 4 > 8) {
            Int64(style.fontSize * 1.3) + 4
        } else {
            8
        })
    } else {
        style
    }
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_TEXT, "", value, "", resourceId, visibleStyle,
        textStyleRuns: textStyleRuns, fieldId: fieldId, operationActionName: operationActionName,
        operationResourceId: operationResourceId,
        displayValueRole: displayValueRole, interactionStyle: interactionStyle,
        ownerInteractionState: ownerInteractionState, identity: identity, readOnly: readOnly)
}

/// Whole-group binding for a static text node (same one-argument contract as
/// the button overload).
public func cjguiComposableText(nodeId: Int64, semanticId: String, value: String,
    boundStyle: CjguiComposableUiBoundStyle, resourceId!: Int64 = -1, fieldId!: String = "",
    displayValueRole!: String = "", operationResourceId!: Int64 = -1,
    operationActionName!: String = "",
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE, identity!: ?CjguiComposableUiIdentity = None,
    readOnly!: Bool = false): CjguiComposableUiNode {
    return cjguiComposableText(nodeId, semanticId, value, boundStyle.style, resourceId: resourceId, fieldId: fieldId,
        displayValueRole: displayValueRole, operationResourceId: operationResourceId,
        operationActionName: operationActionName,
        interactionStyle: boundStyle.interaction, ownerInteractionState: ownerInteractionState, identity: identity,
        readOnly: readOnly)
}

/// Whole-group binding: the component receives ONE bound value carrying both
/// the resolved base style and the interaction paint, so picking the named
/// role once brings hover/pressed/focused/disabled along. Old explicit
/// `style`+`interactionStyle` parameters remain fully compatible; the bound
/// value's fields install in the same order as the explicit pair.
// NODE IDS ARE OPAQUE IDENTITIES, NOT A PROTOCOL (corrected 2026-09-27).
// A press is routed by the node's KIND plus its `isInteractive` / `isReadOnly` flags
// (`CjguiComposableNodeIsPressable` in the native renderer), never by the numeric value of
// `nodeId`. The one id rule the framework enforces is UNIQUENESS: a scene with a duplicated id
// is rejected by name (`duplicate_node_id`), because a hit test and every later event would
// otherwise be ambiguous.
// Range conventions (e.g. "chrome below 1000, document fragments above it") belong to the
// PRODUCT, which routes its own pointer events by those ranges. A control whose id lands inside
// a range the product claims before its activate handler runs has its press consumed there; that
// is a product-side allocation rule, not a framework id space. (Measured 2026-09-25: two
// buttons at 312/313 never activated while identical ones at 116/117 did -- the product's own
// fragment router claimed 312/313 first. Recorded in Pharos Mark's
// `packages/app_services/src/node_id_ranges.cj`.)
public func cjguiComposableButton(nodeId: Int64, semanticId: String, label: String, actionName: String,
    resourceId: Int64, boundStyle: CjguiComposableUiBoundStyle, enabled!: Bool = true,
    operationActionName!: String = "", operationResourceId!: Int64 = -1,
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE, identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return cjguiComposableButton(nodeId, semanticId, label, actionName, resourceId, boundStyle.style, enabled: enabled,
        operationActionName: operationActionName, operationResourceId: operationResourceId,
        interactionStyle: boundStyle.interaction, ownerInteractionState: ownerInteractionState, identity: identity)
}

public func cjguiComposableButton(nodeId: Int64, semanticId: String, label: String, actionName: String,
    resourceId: Int64, style: CjguiComposableUiStyle, enabled!: Bool = true, operationActionName!: String = "",
    operationResourceId!: Int64 = -1,
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE, identity!: ?CjguiComposableUiIdentity = None,
    semanticRole!: Int64 = CJGUI_COMPOSABLE_UI_SEMANTIC_BUTTON, semanticHelp!: String = ""): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_BUTTON, label, label, actionName, resourceId,
        style, enabled: enabled, operationActionName: operationActionName, operationResourceId: operationResourceId,
        interactionStyle: interactionStyle, ownerInteractionState: ownerInteractionState,
        semanticRole: semanticRole, semanticHelp: semanticHelp, identity: identity)
}

public func cjguiComposableTextInput(nodeId: Int64, semanticId: String, label: String, value: String, resourceId: Int64,
    style: CjguiComposableUiStyle, enabled!: Bool = true, readOnly!: Bool = false, fieldId!: String = "",
    operationActionName!: String = "", operationResourceId!: Int64 = -1, displayValueRole!: String = "draft",
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_TEXT_INPUT, label, value, "EDIT_TEXT",
        resourceId, style, enabled: enabled, readOnly: readOnly, fieldId: fieldId,
        operationActionName: operationActionName, operationResourceId: operationResourceId,
        displayValueRole: displayValueRole, interactionStyle: interactionStyle,
        ownerInteractionState: ownerInteractionState)
}

/// Whole-group binding for a text input (same one-argument contract as the
/// button overload).
public func cjguiComposableTextInput(nodeId: Int64, semanticId: String, label: String, value: String, resourceId: Int64,
    boundStyle: CjguiComposableUiBoundStyle, enabled!: Bool = true, readOnly!: Bool = false, fieldId!: String = "",
    operationActionName!: String = "", operationResourceId!: Int64 = -1, displayValueRole!: String = "draft",
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE): CjguiComposableUiNode {
    return cjguiComposableTextInput(nodeId, semanticId, label, value, resourceId, boundStyle.style, enabled: enabled,
        readOnly: readOnly, fieldId: fieldId, operationActionName: operationActionName,
        operationResourceId: operationResourceId, displayValueRole: displayValueRole,
        interactionStyle: boundStyle.interaction, ownerInteractionState: ownerInteractionState)
}

public func cjguiComposableIntegerInput(nodeId: Int64, semanticId: String, label: String, value: String,
    resourceId: Int64, style: CjguiComposableUiStyle, enabled!: Bool = true, readOnly!: Bool = false,
    fieldId!: String = "", operationActionName!: String = "", operationResourceId!: Int64 = -1,
    displayValueRole!: String = "draft",
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_INTEGER_INPUT, label, value, "EDIT_INTEGER",
        resourceId, style, enabled: enabled, readOnly: readOnly, fieldId: fieldId,
        operationActionName: operationActionName, operationResourceId: operationResourceId,
        displayValueRole: displayValueRole, interactionStyle: interactionStyle,
        ownerInteractionState: ownerInteractionState)
}

/// Composes an ordinary multi-line plain-text editor into the same layout,
/// focus, event and semantic-projection path as existing inputs. Its value is
/// a projection only; a consumer routes returned text to its document truth.
public func cjguiComposableMultilineTextInput(nodeId: Int64, semanticId: String, label: String, value: String,
    resourceId: Int64, style: CjguiComposableUiStyle, enabled!: Bool = true, readOnly!: Bool = false,
    fieldId!: String = "", operationActionName!: String = "", operationResourceId!: Int64 = -1,
    displayValueRole!: String = "document", tabInsertsText!: Bool = false,
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT, label, value,
        "EDIT_MULTILINE_TEXT", resourceId, style, enabled: enabled, readOnly: readOnly, fieldId: fieldId,
        operationActionName: operationActionName, operationResourceId: operationResourceId,
        displayValueRole: displayValueRole, tabInsertsText: tabInsertsText, interactionStyle: interactionStyle,
        ownerInteractionState: ownerInteractionState)
}

func cjguiComposableFieldTextInput(nodeId: Int64, semanticId: String, label: String, value: String,
    resourceId: Int64, style: CjguiComposableUiStyle, multiline: Bool, enabled!: Bool, readOnly!: Bool,
    fieldId!: String, operationActionName!: String, operationResourceId!: Int64,
    interactionStyle!: CjguiComposableUiInteractionStyle): CjguiComposableUiNode {
    if (multiline) {
        return cjguiComposableMultilineTextInput(nodeId, semanticId, label, value, resourceId, style,
            enabled: enabled, readOnly: readOnly, fieldId: fieldId, operationActionName: operationActionName,
            operationResourceId: operationResourceId, displayValueRole: "draft", interactionStyle: interactionStyle)
    }
    return cjguiComposableTextInput(nodeId, semanticId, label, value, resourceId, style,
        enabled: enabled, readOnly: readOnly, fieldId: fieldId, operationActionName: operationActionName,
        operationResourceId: operationResourceId, displayValueRole: "draft", interactionStyle: interactionStyle)
}

public func cjguiComposableBooleanInput(nodeId: Int64, semanticId: String, label: String, value: Bool,
    resourceId: Int64, style: CjguiComposableUiStyle, enabled!: Bool = true, fieldId!: String = "",
    operationActionName!: String = "", operationResourceId!: Int64 = -1, displayValueRole!: String = "draft",
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT, label, if (value) {
        "true"
    } else {
        "false"
    }, "EDIT_BOOLEAN", resourceId, style, enabled: enabled, fieldId: fieldId, operationActionName: operationActionName,
        operationResourceId: operationResourceId, displayValueRole: displayValueRole, interactionStyle: interactionStyle,
        ownerInteractionState: ownerInteractionState, semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX)
}

/// Compose one application-owned form descriptor and its current field
/// projection through the ordinary input primitives.  The descriptor supplies
/// the stable field identity and accessible label; the projection supplies
/// only current draft/validation data.  `operationResourceId` is the selected
/// domain record, so human input and external window projection share the
/// same field/action relationship without a second app-maintained mapping.
///
/// This is experimental Cangjie composition, not a validation engine: field
/// rules, permissions and draft writes still enter the application's domain.
func userFacingBoundFieldValidationMessage(descriptor: CjguiSharedFormFieldDescriptor, validationError: String): String {
    // Domains preserve their stable machine reason for external callers and
    // tests.  A normal human-facing field must not expose that implementation
    // vocabulary, so derive a concise message from the public field label.
    if (validationError.contains("required")) {
        return "请填写${descriptor.label}"
    }
    if (validationError.contains("range") || validationError.contains("count")) {
        return "${descriptor.label}超出允许范围"
    }
    if (validationError.contains("invalid") || validationError.contains("format")) {
        return "${descriptor.label}格式无效"
    }
    return "请检查${descriptor.label}"
}

/// Experimental shared presentation for owner-provided form validation.
public func cjguiComposableFormValidationStyle(): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(fontSize: 13.0, textColor: CjguiComposableUiColor(0.9, 0.28, 0.25, 1.0), growX: 1)
}

/// 校验文字样式（**推荐入口**）：跟随主题的 `validation` 角色。浅色主题给深红（白卡 6.42:1）、
/// 深色主题给亮红（深色页 4.7:1），应用不需要自己挑色。
///
/// 保留无参的 `cjguiComposableFormValidationStyle()` 只为兼容旧应用：它用的固定红
/// (0.9,0.28,0.25) 在浅色卡片/页面上只有 3.96:1（不达 AA 4.5:1），新代码请用这个重载。
public func cjguiComposableFormValidationStyle(theme: CjguiComposableUiTheme): CjguiComposableUiStyle {
    return theme.validation
}

public func cjguiComposableBoundFormField(
    containerNodeId: Int64,
    containerSemanticId: String,
    editorNodeId: Int64,
    validationNodeId: Int64,
    descriptor: CjguiSharedFormFieldDescriptor,
    field: CjguiSharedFormFieldProjection,
    operationResourceId: Int64,
    editorStyle: CjguiComposableUiStyle,
    validationStyle: CjguiComposableUiStyle,
    editorSemanticId!: String = "",
    validationSemanticId!: String = "",
    // A domain may supply its own human wording while retaining the stable
    // machine validation reason in the shared field projection. An empty
    // value keeps the compatibility Chinese fallback below.
    validationDisplayMessage!: String = "",
    enabled!: Bool = true,
    readOnly!: Bool = false,
    textOperationActionName!: String = "EDIT_DRAFT_TEXT",
    booleanOperationActionName!: String = "EDIT_DRAFT_BOOLEAN",
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    editorLabel!: String = "",
    helpText!: String = "", unavailableReason!: String = "",
    // R7: explicit visible-label control for the editor. False renders the
    // editor WITHOUT its own label and does NOT fall back to the descriptor
    // label (an external label column already draws it); the accessible name
    // stays the caller's semantic-label assignment. Default true keeps the
    // historical behaviour: an empty editorLabel falls back to descriptor.label.
    editorLabelVisible!: Bool = true,
    multilineText!: Bool = false
): CjguiComposableUiNode {
    if (descriptor.resourceId != field.resourceId || descriptor.fieldId != field.fieldId) {
        throw IllegalArgumentException("composable_bound_form_field_identity_mismatch")
    }
    let effectiveReadOnly = descriptor.readOnly || readOnly
    let group = cjguiComposableVertical(containerNodeId, containerSemanticId, CjguiComposableUiStyle(gap: 3, growX: 1))
    let resolvedEditorSemanticId = if (editorSemanticId.size > 0) {
        editorSemanticId
    } else {
        "${containerSemanticId}-editor"
    }
    let resolvedValidationSemanticId = if (validationSemanticId.size > 0) {
        validationSemanticId
    } else {
        "${containerSemanticId}-validation"
    }
    let label = if (!editorLabelVisible) {
        ""
    } else if (editorLabel.isEmpty()) {
        descriptor.label
    } else {
        editorLabel
    }
    if (descriptor.editorKind == "BOOLEAN") {
        // A boolean has no separate read-only platform role.  Keep it visible
        // but non-interactive rather than allowing a visually read-only
        // switch to dispatch an edit intent.
        group.add(
            cjguiComposableBooleanInput(editorNodeId, resolvedEditorSemanticId, label,
                field.draftText == "true", descriptor.resourceId, editorStyle, enabled: enabled && !effectiveReadOnly,
                fieldId: descriptor.fieldId, operationActionName: booleanOperationActionName,
                operationResourceId: operationResourceId, displayValueRole: "draft", interactionStyle: interactionStyle))
    } else if (descriptor.editorKind == "INTEGER") {
        group.add(
            cjguiComposableIntegerInput(editorNodeId, resolvedEditorSemanticId, label, field.draftText,
                descriptor.resourceId, editorStyle, enabled: enabled, readOnly: effectiveReadOnly, fieldId: descriptor.fieldId,
                operationActionName: textOperationActionName, operationResourceId: operationResourceId,
                displayValueRole: "draft", interactionStyle: interactionStyle))
    } else if (descriptor.editorKind == "TEXT") {
        group.add(
            cjguiComposableFieldTextInput(editorNodeId, resolvedEditorSemanticId, label, field.draftText,
                descriptor.resourceId, editorStyle, multilineText, enabled: enabled, readOnly: effectiveReadOnly,
                fieldId: descriptor.fieldId, operationActionName: textOperationActionName,
                operationResourceId: operationResourceId, interactionStyle: interactionStyle))
    } else {
        throw IllegalArgumentException("composable_bound_form_field_unknown_editor")
    }
    if (field.validationError.size > 0) {
        group.add(
            cjguiComposableText(validationNodeId, resolvedValidationSemanticId,
                if (validationDisplayMessage.size > 0) {
                    validationDisplayMessage
                } else {
                    userFacingBoundFieldValidationMessage(descriptor, field.validationError)
                }, validationStyle, resourceId: descriptor.resourceId, fieldId: descriptor.fieldId,
                displayValueRole: "validation", operationResourceId: operationResourceId))
    }
    let editor = group.children()[0]
    editor.semanticHelp = cjguiComposableFormFieldHelp(descriptor, field,
        validationDisplayMessage: validationDisplayMessage, helpText: helpText,
        readOnly: effectiveReadOnly, enabled: enabled, unavailableReason: unavailableReason)

    return group
}

/// One generic selectable-list row.  The caller owns range lookup and domain
/// selection, while this helper keeps the item's accessible label, displayed
/// title and externally discoverable action/resource relation identical.
public func cjguiComposableSelectableListRow(
    nodeId: Int64,
    semanticId: String,
    item: CjguiComposableUiVirtualListItem,
    actionName: String,
    normalStyle: CjguiComposableUiStyle,
    selectedStyle: CjguiComposableUiStyle,
    isSelected: Bool,
    isFocused: Bool,
    enabled!: Bool = true,
    operationActionName!: String = ""
): CjguiComposableUiNode {
    return cjguiComposableButton(nodeId, semanticId, item.title, actionName, item.resourceId,
        if (isSelected || isFocused) {
            selectedStyle
        } else {
            normalStyle
        }, enabled: enabled, operationActionName: if (operationActionName.size > 0) {
            operationActionName
        } else {
            actionName
        }, operationResourceId: item.resourceId)
}

public func cjguiComposableImage(nodeId: Int64, semanticId: String, localRasterPath: String,
    style: CjguiComposableUiStyle, contentMode!: Int64 = 1, imageResourceId!: String = "",
    imageResourceVersion!: Int64 = 0,
    interactionStyle!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    ownerInteractionState!: Int64 = CjguiComposableUiInteractionState.NONE): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_IMAGE, "", "", "", -1, style,
        imageResourcePath: localRasterPath, imageResourceId: imageResourceId, imageResourceVersion: imageResourceVersion,
        interactionStyle: interactionStyle, ownerInteractionState: ownerInteractionState, imageContentMode: contentMode)
}

/// Normal image component backed by a bounded, immutable PNG transfer value.
/// The offer remains application-owned; no temporary file or native handle is
/// part of the public resource identity. Construction checks the declaration
/// shape and encoded length; every accepted scene, including a rebuild after
/// cache eviction, uses the native PNG dimensions, variant, decode and resource
/// budget admission before replacing the previous scene.
func cjguiComposableTransferImageResourceIdentity(offer: CjguiSharedOperationTransferOffer): String {
    return "cjgui-transfer:${offer.offerIdentity}"
}

public func cjguiComposableImageFromTransfer(nodeId: Int64, semanticId: String,
    offer: CjguiSharedOperationTransferOffer, style: CjguiComposableUiStyle,
    contentMode!: Int64 = 1): CjguiComposableUiNode {
    if (offer.format.kind != "BINARY" || offer.format.identifier != "image/png" ||
        offer.payloadByteCount <= 0 || offer.payloadByteCount > 512 * 1024) {
        throw IllegalArgumentException("image_transfer_requires_bounded_png")
    }
    let identity = cjguiComposableTransferImageResourceIdentity(offer)
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_IMAGE, "", "", "", -1, style,
        imageResourcePath: identity, imageResourceId: identity,
        imageTransferOffer: Some(offer), imageContentMode: contentMode)
}

/// A scroll area accepts zero or one direct content child. Put multiple rows
/// inside a single ordinary container; multiple direct children reject the
/// layout candidate with `scroll_area_requires_at_most_one_child`.
public func cjguiComposableScrollArea(nodeId: Int64, semanticId: String, scrollOffset: Int64,
    style: CjguiComposableUiStyle, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1, style,
        scrollOffset: scrollOffset, enabled: enabled, semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA)
}

/// The same zero-or-one-content container bound to a shared viewport state. The build
/// reads the viewport's requested offset, and the layout reports the accepted
/// extents back through the same object, so a wheel gesture, a reveal and a
/// theme change all flow through ONE definition instead of each author computing
/// coordinates.
public func cjguiComposableScrollArea(nodeId: Int64, semanticId: String, viewport: CjguiComposableUiScrollViewport,
    style: CjguiComposableUiStyle, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1, style,
        scrollOffset: viewport.offset(), scrollViewport: Some(viewport), enabled: enabled,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA)
}

/// Compose a fixed-row list without first creating every logical row. The
/// `contentNodeId` is caller-owned just like ordinary component IDs and must
/// not collide with a row node returned by the source.
public func cjguiComposableVirtualList(nodeId: Int64, semanticId: String, contentNodeId: Int64,
    source: CjguiComposableUiVirtualListSource, state: CjguiComposableUiVirtualListState, rowHeight: Int64,
    rowGap: Int64, overscan: Int64, style: CjguiComposableUiStyle, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1, style,
        scrollOffset: state.scrollOffset(), enabled: enabled, virtualListSource: Some(source),
        virtualListState: Some(state), virtualListContentNodeId: contentNodeId, virtualListRowHeight: rowHeight,
        virtualListRowGap: rowGap, virtualListOverscan: overscan,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA)
}

/// Compose an experimental fixed-row list bound to the caller's shared viewport. Requests
/// stay pending until a scene using that viewport is accepted.
public func cjguiComposableVirtualList(nodeId: Int64, semanticId: String, contentNodeId: Int64,
    viewport: CjguiComposableUiScrollViewport, source: CjguiComposableUiVirtualListSource,
    state: CjguiComposableUiVirtualListState, rowHeight: Int64, rowGap: Int64, overscan: Int64,
    style: CjguiComposableUiStyle, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1, style,
        scrollOffset: state.scrollOffset(), scrollViewport: Some(viewport), enabled: enabled,
        virtualListSource: Some(source), virtualListState: Some(state), virtualListContentNodeId: contentNodeId,
        virtualListRowHeight: rowHeight, virtualListRowGap: rowGap, virtualListOverscan: overscan,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA)
}

/// Compose an experimental variable-height list. The height argument is an
/// unseen-row estimate only: every revealed row is an ordinary Cangjie
/// subtree measured by the normal layout path before it is rendered, hit
/// tested or projected. The fixed-row entry above remains unchanged.
public func cjguiComposableVariableHeightList(nodeId: Int64, semanticId: String, contentNodeId: Int64,
    source: CjguiComposableUiVariableHeightListSource, state: CjguiComposableUiVirtualListState,
    estimatedRowHeight: Int64, rowGap: Int64, overscan: Int64, style: CjguiComposableUiStyle, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1, style,
        scrollOffset: state.scrollOffset(), enabled: enabled, variableHeightListSource: Some(source),
        virtualListState: Some(state), virtualListContentNodeId: contentNodeId, virtualListRowHeight: estimatedRowHeight,
        virtualListRowGap: rowGap, virtualListOverscan: overscan,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA)
}

/// Compose an experimental variable-height list on the caller's shared
/// viewport; the accepted scene remains the authority for its accepted offset.
public func cjguiComposableVariableHeightList(nodeId: Int64, semanticId: String, contentNodeId: Int64,
    viewport: CjguiComposableUiScrollViewport, source: CjguiComposableUiVariableHeightListSource,
    state: CjguiComposableUiVirtualListState, estimatedRowHeight: Int64, rowGap: Int64, overscan: Int64,
    style: CjguiComposableUiStyle, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1, style,
        scrollOffset: state.scrollOffset(), scrollViewport: Some(viewport), enabled: enabled,
        variableHeightListSource: Some(source), virtualListState: Some(state),
        virtualListContentNodeId: contentNodeId, virtualListRowHeight: estimatedRowHeight,
        virtualListRowGap: rowGap, virtualListOverscan: overscan,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA)
}

/// The first child is ordinary base content; subsequent children made with
/// the layer helpers below are painted and hit-tested above it in declaration
/// order.  This is an experimental, Cangjie-owned composition API.
public func cjguiComposableLayerHost(nodeId: Int64, semanticId: String, style: CjguiComposableUiStyle): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_LAYER_HOST, "", "", "", -1, style)
}

/// A popup/menu is placed below its live anchor when possible, otherwise
/// above it and within the host viewport. Its owner is projection context,
/// not a native routing target.
public func cjguiComposableAnchoredLayer(nodeId: Int64, semanticId: String, layerId: String, layerKind: String,
    ownerSemanticId: String, anchorNodeId: Int64, style: CjguiComposableUiStyle): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        layerId: layerId, layerKind: if (layerKind == "popup") {
            "popup"
        } else {
            "menu"
        }, layerOwnerSemanticId: ownerSemanticId, layerAnchorSemanticId: ownerSemanticId,
        layerAnchorNodeId: anchorNodeId)
}

/// Declarative counterpart of `cjguiComposableAnchoredLayer`. The reference
/// is resolved by the owning candidate after any visible virtual rows have
/// been materialised; legacy numeric anchors above remain source-compatible.
public func cjguiComposableAnchoredLayerWithReference(nodeId: Int64, semanticId: String, layerId: String,
    layerKind: String, ownerSemanticId: String, anchor: CjguiComposableUiNodeReference, style: CjguiComposableUiStyle): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        layerId: layerId, layerKind: if (layerKind == "popup") {
            "popup"
        } else {
            "menu"
        }, layerOwnerSemanticId: ownerSemanticId, layerAnchorSemanticId: ownerSemanticId,
        layerAnchorReference: Some(anchor))
}

/// A generic, Cangjie-owned context menu anchored at a pointer location inside
/// the layer host. The accepted owner remains the focus/selection restore
/// target; native input never invokes a menu-specific callback.
public func cjguiComposableContextMenuLayer(nodeId: Int64, semanticId: String, layerId: String,
    ownerSemanticId: String, ownerNodeId: Int64, anchorX: Int64, anchorY: Int64,
    style: CjguiComposableUiStyle, identity!: ?CjguiComposableUiIdentity = None,
    initialFocusReference!: ?CjguiComposableUiNodeReference = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        layerId: layerId, layerKind: "menu", layerOwnerSemanticId: ownerSemanticId,
        layerAnchorSemanticId: ownerSemanticId, layerAnchorNodeId: ownerNodeId,
        layerAnchorAtPoint: true, layerAnchorPointX: anchorX, layerAnchorPointY: anchorY,
        layerInitialFocusReference: initialFocusReference,
        identity: identity)
}

/// Clamp a host-local pointer anchor and menu extent to the accepted host.
public func cjguiComposableContextMenuBounds(host: CjguiComposableUiRect, anchorX: Int64, anchorY: Int64,
    requestedWidth: Int64, requestedHeight: Int64): CjguiComposableUiRect {
    let width = if (requestedWidth > host.width) { host.width } else if (requestedWidth < 0) { 0 } else {
        requestedWidth
    }
    let height = if (requestedHeight > host.height) { host.height } else if (requestedHeight < 0) { 0 } else {
        requestedHeight
    }
    let rawX = host.x + anchorX
    let rawY = host.y + anchorY
    let maxX = host.x + host.width - width
    let maxY = host.y + host.height - height
    let x = if (rawX < host.x) { host.x } else if (rawX > maxX) { maxX } else { rawX }
    let y = if (rawY < host.y) { host.y } else if (rawY > maxY) { maxY } else { rawY }
    return CjguiComposableUiRect(x, y, width, height)
}

/// A dialog centers in the host and contributes an input-blocking backdrop.
/// Closing it is still the controller's ordinary state transition; the host
/// does not invent business confirmation or authorization.
public func cjguiComposableDialogLayer(nodeId: Int64, semanticId: String, layerId: String, ownerSemanticId: String,
    ownerNodeId: Int64, style: CjguiComposableUiStyle, initialFocusNodeId!: Int64 = -1): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        layerId: layerId, layerKind: "dialog", layerOwnerSemanticId: ownerSemanticId,
        layerAnchorSemanticId: ownerSemanticId, layerAnchorNodeId: ownerNodeId, layerIsModal: true,
        layerInitialFocusNodeId: initialFocusNodeId)
}

/// Declarative dialog owner/initial-focus references join the same candidate
/// identity transaction as reusable child components. A missing target rejects
/// the candidate before native staging rather than restoring focus by index.
public func cjguiComposableDialogLayerWithReference(nodeId: Int64, semanticId: String, layerId: String,
    ownerSemanticId: String, owner: CjguiComposableUiNodeReference, style: CjguiComposableUiStyle,
    initialFocus!: ?CjguiComposableUiNodeReference = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        layerId: layerId, layerKind: "dialog", layerOwnerSemanticId: ownerSemanticId,
        layerAnchorSemanticId: ownerSemanticId, layerAnchorReference: Some(owner), layerIsModal: true,
        layerInitialFocusReference: initialFocus)
}

/// Per-turn drain bound shared by the window event loop and its platform-free
/// probe.  Native keeps the FIFO bounded too, but this second bound ensures a
/// continuous producer cannot prevent projection, external connection work or
/// the next macOS run-loop turn from running.
public class CjguiComposableUiEventDrainBudget {
    private var remaining: Int64
    public init(limit!: Int64 = 64) {
        this.remaining = if (limit > 0) {
            limit
        } else {
            1
        }
    }
    public func consumeOne(): Bool {
        if (remaining <= 0) {
            return false
        }
        remaining -= 1
        return true
    }
}
