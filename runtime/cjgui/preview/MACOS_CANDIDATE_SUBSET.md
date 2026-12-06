# macOS 首版候选公共子集

本页限定本包可供普通应用消费的公共面，配合 [开发入口](MACOS_DEVELOPER_QUICKSTART.md)、
[宿主](../MACOS_APPLICATION_HOST.md)、[字段控件](../FIELD_CONTROLS.md)、
[布局](../LAYOUT_PRIMITIVES.md) 和 [公开编辑客户端](../shared_operation_core/GENERATED_EDITING.md) 使用。
这是本地 SDK 候选的范围说明；导出、编译、窗口运行、连续消费、真实 VoiceOver 和性能分别取证，
本页不把待验项写成通过，也不替代包内 `source-manifest.json`、`source-lock.json` 与运行实例身份。
首版候选的机器可读清单是 [public_api_stability.json](../public_api_stability.json)，
逐项签名见 [PUBLIC_API.md](../PUBLIC_API.md)；本包版本保持 `0.0.0`，不宣布 stable 或二进制 ABI。

## 平台、来源与稳定性

- 当前参考消费平台是 macOS，工具链为 Cangjie 1.1.3、Apple Command Line Tools/macOS SDK；
  创建器和 Python 客户端要求 Python 3.11+。CPU 架构、系统版本和实际编译配置以该候选构建来源记录为准。
  Windows/OHOS/Linux 的既有交付不由本包推定同版或通过。
- 首版候选的唯一事实源是 `public_api_stability.json`（format 1），共 632 项，其中 383 个 `supported`
  （顶层 351、成员 32）和 249 个 `experimental`；清单外公共符号默认 `experimental`。
  32 个成员含 23 个三组视觉成员、7 个 F6 宿主/事件/节点生命周期成员和 2 个 Wave 14 关闭成员。
  `supported` 在同一首版候选线内按 `additive_only` 承诺源码向后兼容，`abi_promise` 为
  `none`。当前公开生成 `SURFACE` 报告 `version=1.0`、`stability=experimental` 和
  `compatibility=additive_only`，subset 为 `host,layout,fields,commands,identity,generated,read_write`。
  这些发现字段描述生成协议。仓颉符号的等级和兼容范围按清单中的声明与成员签名逐项核对。
- 本包客户端接受 surface major 1、公开运输协议 `2`；结构语法支持 format 1 和
  `GENERATED_UI_STRUCTURE 2`，界面文件是 `cjgui.ui-document` v1，CHOICE 是 v1。
  缺失 surface 的旧生产者仍可读取；显式不兼容 major/protocol/compatibility 会具名拒绝。
  客户端支持语法不表示当前应用已登记相应能力，须读取实际 catalog 的 SURFACE/SUPPORT/EVIDENCE。
- SDK 的 format-2 source lock 固定共同源、native 输入、脚本、模板、资产，以及
  `GENERATED_EDITING.md`、`DOCUMENT_CLIENT.md`、skill 全文和首版公共契约
  （`public_api_stability.json`、`PUBLIC_API.md`、`preview/RELEASE-NOTES.md`、
  `preview/MACOS_PERFORMANCE_BASELINE.md`、`scripts/check_public_api.py`）；普通公共文档
  不在该锁的覆盖范围，其实际内容由 source manifest 的逐文件哈希核对。应用的 `.cjgui/macos-build/build-provenance.json`
  另记实际准备输入、native 归档、链接与可执行文件。包名、日期或 Git HEAD 不能替代这些身份。
  实验性 v6 `cjgui-app-dev` 随包携带，是否被某宿主发现/加载仍须分别核实。

## 首版候选 supported 入口（清单锁定）

`supported` 的完整签名范围由 `write-doc` 生成到 [PUBLIC_API.md](../PUBLIC_API.md)；
下面按清单原样列出入口名称，三组视觉入口另列限制与发布门。特效组重点核对
「裁剪容器内子节点外投影」：容器内保留子节点投影，容器边界外按裁剪链裁掉
子节点外投影。

### 顶层入口（351）

#### business（35）

`CjguiSharedOperationActionArgument`、`CjguiSharedOperationActionDescriptor`、`CjguiSharedOperationActionInvocation`、`CjguiSharedOperationActionResult`、`CjguiSharedOperationChangeDomain`、`CjguiSharedOperationChangeEntry`、`CjguiSharedOperationChanges`、`CjguiSharedOperationContextSnapshot`、`CjguiSharedOperationDomain`、`CjguiSharedOperationExternalActionScope`、`CjguiSharedOperationExternalAuthorization`、`CjguiSharedOperationExternalConnection`、`CjguiSharedOperationField`、`CjguiSharedOperationFrame`、`CjguiSharedOperationGeneratedUiProvider`、`CjguiSharedOperationGeneratedUiSubmit`、`CjguiSharedOperationImageOwner`、`CjguiSharedOperationImageOwnerDomain`、`CjguiSharedOperationList`、`CjguiSharedOperationParameterDescriptor`、`CjguiSharedOperationRangeRead`、`CjguiSharedOperationRangeReadDomain`、`CjguiSharedOperationRecord`、`CjguiSharedOperationResource`、`CjguiSharedOperationSnapshot`、`CjguiSharedOperationTargetedContextDomain`、`CjguiSharedOperationTargetedGeneratedUiProvider`、`CjguiSharedOperationTreeSelectionProvider`、`CjguiSharedOperationTreeSelectionResult`、`CjguiSharedOperationValue`、`CjguiSharedOperationWindowNode`、`CjguiSharedOperationWindowProgress`、`CjguiSharedOperationWindowProgressTargetProvider`、`CjguiSharedOperationWindowProjection`、`CjguiSharedOperationWindowProjectionTargetProvider`

#### collection（40）

`CJGUI_COMPOSABLE_UI_COLLECTION_INDEX_ENCODING`、`CJGUI_COMPOSITE_ELEMENT_ACTION`、`CJGUI_COMPOSITE_ELEMENT_CONTAINER`、`CJGUI_COMPOSITE_ELEMENT_FIELD`、`CJGUI_COMPOSITE_ELEMENT_PRESET`、`CJGUI_COMPOSITION_NODE_ELEMENT`、`CJGUI_COMPOSITION_NODE_HORIZONTAL`、`CJGUI_COMPOSITION_NODE_LABEL`、`CJGUI_COMPOSITION_NODE_VERTICAL`、`CJGUI_COMPOSITION_PRESENTATION_SELECT`、`CJGUI_COMPOSITION_PRESENTATION_TEXT`、`CJGUI_GENERATED_INTENT_FIELD_EDIT`、`CjguiCollectionWorkspace`、`CjguiComposableUiCollectionIndexFacts`、`CjguiComposableUiCollectionIndexProjection`、`CjguiComposableUiCollectionIndexRow`、`CjguiComposableUiCollectionOrder`、`CjguiComposableUiCollectionSelection`、`CjguiComposableUiCollectionSelectionSnapshot`、`CjguiComposableUiCollectionViewCodec`、`CjguiComposableUiCollectionViewSnapshot`、`CjguiComposableUiCollectionViewState`、`CjguiComposableUiFlatCollectionOrder`、`CjguiCompositeBuildContext`、`CjguiCompositeComponentFactory`、`CjguiCompositeComponentSpec`、`CjguiCompositeElementBinding`、`CjguiCompositeElementSpec`、`CjguiCompositionParameter`、`CjguiCompositionTemplateNode`、`CjguiGeneratedCollectionView`、`CjguiGeneratedUiCollection`、`CjguiGeneratedUiIntent`、`CjguiRuntimeCompositionDefinition`、`cjguiComposableUiCollectionIndexRange`、`cjguiComposableUiCollectionIndexText`、`cjguiCompositionDefinitionPayload`、`cjguiCompositionReferences`、`cjguiNavigateGeneratedCollection`、`cjguiStageRuntimeCompositions`

#### commands（13）

`CjguiCommandPalette`、`CjguiCommandPresentation`、`CjguiCommandToolbarMetadata`、`CjguiCommandToolbarStyle`、`CjguiComposableUiCommand`、`CjguiComposableUiContextMenuRequest`、`CjguiComposableUiContextMenuRequestHandler`、`CjguiComposableUiShortcut`、`CjguiContextCommandMenu`、`CjguiContextCommandMenuStyle`、`CjguiContextMenuCommandSource`、`cjguiCommandToolbarCommandId`、`cjguiComposableCommandToolbar`

#### document（28）

`CJGUI_UI_DOCUMENT_POLICY_REPLACE`、`CjguiGeneratedUiDocumentSession`、`CjguiRangeTextEditOutcome`、`CjguiRangeTextEditSink`、`CjguiRangeTextSlice`、`CjguiRangeTextSource`、`CjguiTextDocument`、`CjguiTextDocumentFileBinding`、`CjguiTextDocumentLifecycleDomain`、`CjguiTextDocumentRange`、`CjguiTextDocumentSnapshot`、`CjguiTextDocumentWorkspace`、`CjguiUiDocumentCloseGuard`、`CjguiUiDocumentHistoryAccess`、`CjguiUiDocumentHistoryPolicy`、`CjguiUiDocumentSessionResult`、`CjguiUiDocumentSessionState`、`CjguiUiDocumentSubmit`、`CjguiUiDocumentSurface`、`CjguiUiDocumentTicket`、`CjguiUiDocumentWorkspace`、`cjguiAlignToUtf8Boundary`、`cjguiNextUiDocumentSurfaceIdentity`、`cjguiUiDocumentDigest`、`cjguiUtf16Length`、`cjguiUtf16OffsetToUtf8`、`cjguiUtf8Length`、`cjguiValidUtf8End`

#### fields（20）

`CJGUI_NUMERIC_STEP_DOWN`、`CJGUI_NUMERIC_STEP_UP`、`CjguiChoiceGroup`、`CjguiChoiceGroupStyle`、`CjguiChoiceOption`、`CjguiNumericStepper`、`CjguiNumericStepperBinding`、`CjguiNumericStepperPreset`、`CjguiNumericStepperStyle`、`CjguiSelect`、`CjguiSelectFieldBinding`、`CjguiSelectOption`、`CjguiSharedAvailability`、`CjguiSharedEditableFormDomain`、`CjguiSharedFieldRule`、`CjguiSharedFormBinding`、`CjguiSharedFormFieldDescriptor`、`CjguiSharedFormFieldProjection`、`CjguiSharedFormSnapshot`、`CjguiTooltip`

#### generated（32）

`CJGUI_GENERATED_PRESENTATION_IMAGE`、`CjguiGeneratedFieldRangeSession`、`CjguiGeneratedMotionRegistry`、`CjguiGeneratedUiAcceptedDocument`、`CjguiGeneratedUiAcceptedInstance`、`CjguiGeneratedUiActionResult`、`CjguiGeneratedUiActionSpec`、`CjguiGeneratedUiCapabilityCatalog`、`CjguiGeneratedUiComponentSpec`、`CjguiGeneratedUiEncoding`、`CjguiGeneratedUiFieldSpec`、`CjguiGeneratedUiFormBinding`、`CjguiGeneratedUiFormFeedback`、`CjguiGeneratedUiImageResourceSpec`、`CjguiGeneratedUiMultiObjectBinding`、`CjguiGeneratedUiNodeSpec`、`CjguiGeneratedUiObjectBinding`、`CjguiGeneratedUiObservationSource`、`CjguiGeneratedUiObservationTracker`、`CjguiGeneratedUiPresentation`、`CjguiGeneratedUiPropertySpec`、`CjguiGeneratedUiRegionBinding`、`CjguiGeneratedUiStructureHolder`、`CjguiGeneratedUiWindowRegion`、`CjguiGeneratedUiWorkspaceCatalog`、`cjguiComposableImageResource`、`cjguiGeneratedUiAcceptedInstances`、`cjguiGeneratedUiBindingRevision`、`cjguiGeneratedUiGeometryRevision`、`cjguiGeneratedUiInstanceRevision`、`cjguiGeneratedUiSectionPayload`、`cjguiGeneratedUiSnapshotPayload`

#### host（8）

`CjguiApplicationHost`、`CjguiMacosApplication`、`CjguiMacosApplicationExitDecisionLifecycle`、`CjguiMacosApplicationExitDecisionProvider`、`CjguiMacosApplicationHost`、`CjguiMacosApplicationWindowConfiguration`、`cjguiCreatePlatformApplicationHost`、`cjguiRunMacosApplication`

#### identity（4）

`CjguiComposableUiIdentity`、`CjguiComposableUiIdentityRegistry`、`CjguiComposableUiIdentityScope`、`CjguiComposableUiNodeReference`

#### layout（152）

`CJGUI_COMPOSABLE_UI_ALIGN_CENTER`、`CJGUI_COMPOSABLE_UI_ALIGN_END`、`CJGUI_COMPOSABLE_UI_ALIGN_START`、`CJGUI_COMPOSABLE_UI_ALIGN_STRETCH`、`CJGUI_COMPOSABLE_UI_BUTTON`、`CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE`、`CJGUI_COMPOSABLE_UI_EVENT_FOCUS`、`CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN`、`CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL`、`CJGUI_COMPOSABLE_UI_EVENT_POINTER_END`、`CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE`、`CJGUI_COMPOSABLE_UI_EVENT_SELECTION_CHANGED`、`CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED`、`CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT`、`CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_DARK`、`CJGUI_COMPOSABLE_UI_SCROLL_AREA`、`CJGUI_COMPOSABLE_UI_SLIDER`、`CJGUI_COMPOSABLE_UI_SPLIT_HANDLE`、`CJGUI_COMPOSABLE_UI_TABLE_COLUMN_RESIZE_ACTION`、`CJGUI_COMPOSABLE_UI_TEXT`、`CJGUI_COMPOSABLE_UI_TEXT_INPUT`、`CJGUI_CONTENT_EMPTY`、`CJGUI_EMPTY_NO_DATA`、`CJGUI_EMPTY_NO_MATCH`、`CJGUI_STATUS_ERROR`、`CJGUI_STATUS_INFO`、`CJGUI_STATUS_SUCCESS`、`CJGUI_STATUS_WARNING`、`CJGUI_UI_MODIFIER_COMMAND`、`CJGUI_UI_MODIFIER_SHIFT`、`CjguiComposableUiActionItem`、`CjguiComposableUiBusinessOwnerRevisionProvider`、`CjguiComposableUiCardGridCardContext`、`CjguiComposableUiCardGridNavigation`、`CjguiComposableUiCardGridSource`、`CjguiComposableUiCardGridSpec`、`CjguiComposableUiColor`、`CjguiComposableUiColorScheme`、`CjguiComposableUiComponentRegistry`、`CjguiComposableUiController`、`CjguiComposableUiDispatchResult`、`CjguiComposableUiEffectGroup`、`CjguiComposableUiEvent`、`CjguiComposableUiFallbackTextMeasurer`、`CjguiComposableUiFilteredListSource`、`CjguiComposableUiInteractionState`、`CjguiComposableUiInteractionStyle`、`CjguiComposableUiLayoutEngine`、`CjguiComposableUiLayoutNode`、`CjguiComposableUiNamedStyle`、`CjguiComposableUiNamedStyleCatalog`、`CjguiComposableUiNode`、`CjguiComposableUiPaintStyle`、`CjguiComposableUiPlatformAccentConsumer`、`CjguiComposableUiPlatformStateCodec`、`CjguiComposableUiPlatformStateTracker`、`CjguiComposableUiPlatformThemeConsumer`、`CjguiComposableUiPointerCaptureVersionProvider`、`CjguiComposableUiRect`、`CjguiComposableUiScene`、`CjguiComposableUiSceneRefreshParticipant`、`CjguiComposableUiScrollViewport`、`CjguiComposableUiSliderAppearance`、`CjguiComposableUiSliderCaptureMapping`、`CjguiComposableUiSliderCaptureProvider`、`CjguiComposableUiSliderGeometry`、`CjguiComposableUiSplitAxis`、`CjguiComposableUiSplitGeometry`、`CjguiComposableUiSplitState`、`CjguiComposableUiStyle`、`CjguiComposableUiTabPage`、`CjguiComposableUiTableColumn`、`CjguiComposableUiTableColumnLayout`、`CjguiComposableUiTableRowAction`、`CjguiComposableUiTableSource`、`CjguiComposableUiTableStyle`、`CjguiComposableUiTabsState`、`CjguiComposableUiTextStyleRun`、`CjguiComposableUiTheme`、`CjguiComposableUiThemePreference`、`CjguiComposableUiTreeContentUpdate`、`CjguiComposableUiTreeContentUpdateSource`、`CjguiComposableUiTreeDataSource`、`CjguiComposableUiTreeListSource`、`CjguiComposableUiTreeNode`、`CjguiComposableUiTreeProjection`、`CjguiComposableUiTreeSelection`、`CjguiComposableUiVariableHeightListItem`、`CjguiComposableUiVariableHeightListSource`、`CjguiComposableUiVirtualListItem`、`CjguiComposableUiVirtualListSource`、`CjguiComposableUiVirtualListState`、`CjguiComposableUiWindow`、`CjguiComposableUiWindowBackgroundProvider`、`CjguiComposableUiWindowCloseLifecycle`、`CjguiComposableUiWorkSession`、`CjguiContentFeedback`、`CjguiContentStateSpec`、`CjguiContentStateStyle`、`CjguiFontResourceReference`、`CjguiFontResourceRegistry`、`CjguiFontResourceSpec`、`CjguiFormFeedbackPolicy`、`CjguiFormFeedbackProjection`、`CjguiFormFeedbackSummaryStyle`、`CjguiMacosInspector`、`CjguiProgressFeedback`、`CjguiProgressSpec`、`CjguiSearchableSelectionItem`、`CjguiSearchableSelectionPanel`、`CjguiSharedDetailFieldState`、`CjguiStatusFeedback`、`CjguiStatusMessageSpec`、`CjguiStatusMessageStyle`、`CjguiTextSession`、`CjguiWindowBackgroundPolicy`、`cjguiComposableAnchoredLayer`、`cjguiComposableAnchoredLayerWithReference`、`cjguiComposableAspectRatio`、`cjguiComposableBooleanInput`、`cjguiComposableBoundFormField`、`cjguiComposableButton`、`cjguiComposableDialogLayerWithReference`、`cjguiComposableFieldSlider`、`cjguiComposableFormFeedbackSummary`、`cjguiComposableFormValidationStyle`、`cjguiComposableHorizontal`、`cjguiComposableImage`、`cjguiComposableIntegerInput`、`cjguiComposableLayerHost`、`cjguiComposableMultilineTextInput`、`cjguiComposableScopedActionRow`、`cjguiComposableScopedSplitView`、`cjguiComposableScrollArea`、`cjguiComposableSlider`、`cjguiComposableSpacer`、`cjguiComposableStack`、`cjguiComposableTabs`、`cjguiComposableText`、`cjguiComposableTextInput`、`cjguiComposableTree`、`cjguiComposableUiColorToken`、`cjguiComposableUiPaintOverlay`、`cjguiComposableVariableHeightList`、`cjguiComposableVertical`、`cjguiComposableVirtualList`、`cjguiComposableWrap`、`cjguiFocusFormFeedback`、`cjguiGeneratedSliderComponent`、`cjguiSharedEditableDetailFields`、`cjguiSliderThumbBounds`、`cjguiSliderValueForPointer`

#### visual_animation（5）

`CjguiComposableUiAnimationEasing`、`CjguiComposableUiAnimationSpec`、`CjguiComposableUiPositionStatus`、`CjguiComposableUiPositionValue`、`CjguiComposableUiReduceMotion`

#### visual_effects（3）

`CjguiComposableUiGradientStop`、`CjguiComposableUiLinearGradient`、`CjguiComposableUiShadowStyle`

#### visual_vector（11）

`CJGUI_COMPOSABLE_UI_VECTOR_CAP_BUTT`、`CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND`、`CJGUI_COMPOSABLE_UI_VECTOR_CAP_SQUARE`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_BEVEL`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_MITER`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND`、`CjguiComposableUiVectorColor`、`CjguiComposableUiVectorGeometry`、`CjguiComposableUiVectorPaint`、`CjguiComposableUiVectorPoint`、`cjguiComposableVectorGraphic`

### 成员入口（32）

成员按 `owner.member` / `owner.init` 登记，`init` 保留全部公开重载；
逐项签名见 [PUBLIC_API.md](../PUBLIC_API.md)。其中 23 项为三组视觉成员，
7 项为 F6 状态卡使用的宿主/事件/节点生命周期成员，2 项为 Wave 14 新增的关闭成员。

- `CjguiComposableUiAnimationSpec.spring`（func）
- `CjguiComposableUiAnimationSpec.tween`（func）
- `CjguiComposableUiColor.init`（init）
- `CjguiComposableUiEvent.eventKind`（let）
- `CjguiComposableUiGradientStop.init`（init）
- `CjguiComposableUiLinearGradient.init`（init）
- `CjguiComposableUiNode.add`（func）
- `CjguiComposableUiPositionStatus.active`（let）
- `CjguiComposableUiPositionStatus.presented`（let）
- `CjguiComposableUiPositionStatus.target`（let）
- `CjguiComposableUiPositionValue.x`（let）
- `CjguiComposableUiPositionValue.y`（let）
- `CjguiComposableUiReduceMotion.isEnabled`（func）
- `CjguiComposableUiShadowStyle.init`（init）
- `CjguiComposableUiStyle.init`（init）
- `CjguiComposableUiVectorColor.init`（init）
- `CjguiComposableUiVectorGeometry.polyline`（func）
- `CjguiComposableUiVectorGeometry.simplePolygon`（func）
- `CjguiComposableUiVectorPaint.init`（init）
- `CjguiComposableUiVectorPoint.init`（init）
- `CjguiComposableUiWindow.animateNodeTranslation`（func）
- `CjguiComposableUiWindow.animatedNodeTranslation`（func）
- `CjguiComposableUiWindow.consumeApplicationExitRequest`（func）
- `CjguiComposableUiWindow.needsAnimationTick`（func）
- `CjguiComposableUiWindow.reduceMotionEnabled`（func）
- `CjguiComposableUiWindow.setReduceMotionEnabled`（func）
- `CjguiMacosApplicationHost.close`（func）
- `CjguiMacosApplicationHost.isOpen`（func）
- `CjguiMacosApplicationHost.pumpOneTurn`（func）
- `CjguiMacosApplicationHost.requestClose`（func）
- `CjguiMacosApplicationHost.start`（func）
- `CjguiMacosApplicationHost.window`（func）

### 三组视觉入口（42 个入口 / 43 条声明）

三组入口的人工观察仍待完成。正式签核由包外验证账本按最终导出身份登记。

#### 特效组 `visual_effects`

- 状态：F2 定稿；F6 包外自动窗口证据已记录（含渐变与裁剪投影）
- 必需入口：`CjguiComposableUiLinearGradient`、`CjguiComposableUiLinearGradient.init`、`CjguiComposableUiGradientStop`、`CjguiComposableUiGradientStop.init`、`CjguiComposableUiShadowStyle`、`CjguiComposableUiShadowStyle.init`、`CjguiComposableUiColor.init`、`CjguiComposableUiStyle.init`
- 限制：
  1. 线性渐变用 2–4 个色标，坐标与色标位置须有限且在 [0,1]；非法声明被拒绝，Style 不挂载该渐变（src/composable_ui_effects.cj:28-37,229-251）。
  2. 子节点使用矩形外投影，只参与绘制。偏移范围 [-4096,4096]、blur [0,256]、spread [0,128]，单位为逻辑点（src/composable_ui_effects.cj:196-205）。
  3. 容器用 clipsContent: true、cornerRadius: 正值，把带投影的子节点靠近裁剪边界。窗口验收同时看容器内保留的投影和容器边界外被裁掉的投影；布局裁剪圆角随 padding 缩小（src/composable_ui_layout_engine.cj:383-395，native/cjgui_macos_frame_pipelines.m:13-21）。

#### 动画组 `visual_animation`

- 状态：F2 定稿；F6 包外自动窗口证据已记录（含中途重定目标、末帧保持与减少动态效果）
- 必需入口：`CjguiComposableUiWindow.animateNodeTranslation`、`CjguiComposableUiWindow.animatedNodeTranslation`、`CjguiComposableUiWindow.needsAnimationTick`、`CjguiComposableUiWindow.setReduceMotionEnabled`、`CjguiComposableUiWindow.reduceMotionEnabled`、`CjguiComposableUiAnimationSpec`、`CjguiComposableUiAnimationSpec.tween`、`CjguiComposableUiAnimationSpec.spring`、`CjguiComposableUiAnimationEasing`、`CjguiComposableUiPositionStatus`、`CjguiComposableUiReduceMotion`、`CjguiComposableUiReduceMotion.isEnabled`、`CjguiComposableUiPositionValue`、`CjguiComposableUiPositionStatus.target`、`CjguiComposableUiPositionStatus.presented`、`CjguiComposableUiPositionStatus.active`、`CjguiComposableUiPositionValue.x`、`CjguiComposableUiPositionValue.y`
- 限制：
  1. 位置过渡替换节点布局后的局部平移（逻辑点），目标须有限且在 [-1024,1024]，且身份须是窗口已接受的节点（src/composable_ui_window_motion.cj:346-371,428-433）。
  2. 规格：tween 时长 0..10000 ms；spring 刚度 1..10000、阻尼比 0.05..10；越界夹到合法域，NaN/±Infinity 由 isRejected() 识别（src/composable_ui_animation.cj:91-114）。
  3. 减少动态效果由关到开时活动通道立即收敛到目标；needsAnimationTick() 在暂停或窗口关闭时也为假（src/composable_ui_window.cj:1888-1892,1965-1968）。
  4. 每窗动画绑定上限 1024（src/composable_ui_animation_driver.cj:11）。
  5. 位置读回的 presented 是最近一次 native 接受的局部位移，实际可见的中途改目标、减少动效和停帧由 F6 实窗验证（src/composable_ui_position_motion.cj:74-97）。

#### 矢量图形组 `visual_vector`

- 状态：F2 定稿；F6 包外自动窗口证据已记录（含折线、填充/描边多边形与缩放命中）
- 必需入口：`cjguiComposableVectorGraphic`、`CjguiComposableUiVectorGeometry`、`CjguiComposableUiVectorGeometry.polyline`、`CjguiComposableUiVectorGeometry.simplePolygon`、`CjguiComposableUiVectorPoint`、`CjguiComposableUiVectorPoint.init`、`CjguiComposableUiVectorColor`、`CjguiComposableUiVectorColor.init`、`CjguiComposableUiVectorPaint`、`CjguiComposableUiVectorPaint.init`、`CJGUI_COMPOSABLE_UI_VECTOR_CAP_BUTT`、`CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND`、`CJGUI_COMPOSABLE_UI_VECTOR_CAP_SQUARE`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_MITER`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_BEVEL`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND`
- 限制：
  1. 折线 2..12 点且须有可见描边；简单多边形 3..12 点、首尾点不同、面积非零、不自交；点须有限且在 viewBox 内，viewBox 有限且大于 0；非法一律返回 None（src/composable_vector_graphics.cj:11,247-332）。
  2. 颜色各分量在 [0,1]；cap 取 CAP_BUTT..CAP_SQUARE（1..3），join 取 JOIN_MITER..JOIN_ROUND（1..3）（src/composable_vector_graphics.cj:45-119）。
  3. 用新布局尺寸放大同一个 viewBox，几何随节点解析后的布局边界缩放。Style.scaleX/scaleY 只改变绘制，命中沿未缩放矩形与几何路径（src/composable_vector_graphics_component.cj:3-10，src/composable_ui_style.cj:80-86）。
  4. interactive: true 且 actionName 非空时走已接受几何命中。F6 放大后点原范围之外的新增几何区域并核同一业务状态，再点外接框内的几何外空白并核状态保持（src/composable_vector_graphics_component.cj:7-10，src/composable_ui_layout_node.cj:191-197）。

可运行的 `polyline` 与 `simplePolygon` 完整用法见
[adaptive_layout_public_consumer](../examples/adaptive_layout_public_consumer/README.md)
（导出包根为 `consumers/adaptive_layout_public_consumer/README.md`）。

### 源码兼容与废弃

- `supported` 入口不改名、不删除，不改既有参数的顺序、类型、是否必填和默认值语义；
  允许新增符号、新增重载和新增可选命名参数。
- 枚举新增或删除取值会破坏使用方的穷举匹配，按不兼容变更处理。
- 需要移除或破坏性变更时，先标 `deprecated` 并写入 `preview/RELEASE-NOTES.md`，
  至少保留一个候选周期。
- 清单外的入口维持 `experimental`，没有源码兼容承诺；SDK 仍按源码交付。

### 1 GiB 与性能实测范围

v1 的首页滚动资源已通过两进程各 19/19 篇笔记的固定负载验证。受改动影响的首页资源、
首次切窄窗口和 16/32 ms 交互待合流复测，见 [macOS 性能与容量基线](MACOS_PERFORMANCE_BASELINE.md)。
真实 1 GiB 文稿编辑已在 v1 完成：原稿 1,073,741,824 B，SHA-256
`5a12178877d7fd4f8335e873b582075b6ab8b4810a66b91fd1224463c7905283`；用
PharosMarkR73（可执行文件 SHA-256
`e84fff6cb0d3c17f737ae6110a4e575509d34c89d6baeabbf143c6a1ab5af47e`）完成
首/中/尾编辑、跨块替换、撤销/重做、保存、退出和新进程重开续写，两个进程均
exit 0；首存 1,073,741,333 B
`3e7d997e4d5d9a3f87e50c63712993fc94fefb2c2b820729898517635917f59f`，
二存 1,073,741,336 B
`9638e09e86a9030457ac3c9756da561be2fd4a99562a5a19e9c0445c4154ab54`。
整篇跨文稿复制粘贴的最高干净往返档为 128 MiB（32 MiB 与 128 MiB 均完成，
B 为 33,554,517 B / 134,217,813 B），1 GiB 整篇跨稿未测。历史
r32/r43/r55/r70/r72 原数只对原版本有效，不替代当前候选结果。

## 包内公共面

| 范围 | 普通消费入口与边界 |
| --- | --- |
| 宿主/窗口 | `CjguiMacosApplication` / `CjguiMacosApplicationHost`、公开 controller、普通事件/场景刷新与关闭决策；AppKit 访问遵守主线程。运行器处理本应用 native、bundle、资源、rpath 与签名。 |
| 布局/主题 | Vertical/Horizontal、Wrap、Stack/LayerHost、ScrollArea、Split、Tabs 和已登记 Image；约束、grow、对齐、平移、裁剪与主题角色按同版布局/样式文档。应用显式登记允许的生成词汇，不隐式开放任意组件。 |
| 字段/命令 | TEXT/INTEGER/BOOLEAN、公共 bound form helper、数值步进与已登记选择控件；动作、参数类型、范围、可用性和原因来自领域 owner/共同声明，菜单、工具栏与按钮可投影同一命令。 |
| 身份/业务 | 稳定 field/resource/node/instance key 与 owner target/incarnation；业务值、草稿、校验、版本、Apply/Cancel 和持久化归应用。位置或可见性不是 owner 身份或授权。 |
| 手写/生成/混合 | `CjguiGeneratedUiFormBinding` 与 `CjguiGeneratedUiWindowRegion`；多对象用 `CjguiGeneratedUiMultiObjectBinding` 和应用对象适配，事件与范围会话复用既有 accepted 绑定，不另造草稿或输入状态机。 |
| 受限集合/组合 | 应用登记的集合、稳定 key、accepted mount/viewport、定向 reveal；受预算约束的组合定义、嵌套引用和单次候选原子发布。预算读取实际 `BOUNDS`/`COMPOSITION_BUDGET`，不可写死为所有应用能力。 |
| 界面文档 | `CjguiGeneratedUiDocumentSession` / `CjguiUiDocumentWorkspace`、预览/确认/取消、保存/打开/另存及可选会话内 undo/redo；文档保存已接受 UI 定义，与业务 Apply/保存分开。 |
| 公开客户端 | 随包 `cjgui_generated_client.py`、`cjgui_generated_edit.py` 与共享操作客户端；发现、原子快照、计划/票据、精确读回、字段写入、动作及历史均走既有端点。默认不开连接，应用只授权必要操作。 |

布局、主题或界面文件的变化不自行 Apply 业务草稿。重排保留稳定 field/instance/owner 身份时，
可继续消费同一草稿；跨 owner、旧节点、旧 accepted 绑定和过期计划按实际身份检查拒绝。
文档历史只撤销已接受 UI 定义，不回滚业务值、焦点、授权或文件外部改动，也不占用正文 Cmd-Z。
历史默认关闭；启用时按应用选择的有界 policy 保存，会话结束不持久化历史。

## 一份字段声明与只读兼容

字段声明签名保留原参数并增量提供 `readOnly`：

```cangjie
CjguiSharedFormFieldDescriptor(resourceId: Int64, fieldId: String,
    label: String, editorKind: String, required!: Bool = false,
    minimum!: Int64 = 0, maximum!: Int64 = 0,
    maximumLength!: Int64 = 0, readOnly!: Bool = false)
```

`readOnly=false` 保持既有构造的默认可写行为。`readOnly=true` 是字段声明事实，
与临时 owner 不可用、组件禁用及校验错误不同；只读字段仍可显示、读取和选择文本。
手写 bound helper 和生成输入从同一声明继承它；整数步进输入与 ± 同时遵守它。
应用的真实 writer 仍须保留 `field_read_only` 拒绝，不能仅靠灰色外观保护数据。
生成候选不能把只读声明降为可写，公开字段读回的 `READONLY`/typed `read_only`
与 available/reason 必须描述同一事实。当前 producer 显式输出 `READONLY 0|1`；
旧 producer 未给此 token 时 typed `read_only` 为 `None`，非法 token 具名拒绝，
不能把缺失信息推断成已验证可写或只读。

字段 ID、标签、required、TEXT 的 Unicode scalar 长度及 INTEGER 的 minimum/maximum
只定义一次，校验、手写构建、生成 catalog 与 owner writer 消费这一来源。
业务规则在建项/编译时更改不代表支持运行时 schema 迁移。

## 参数、拒绝与完成

- 字段写入使用公开动作的类型和 `expectedDraftVersion`，Apply/Cancel 使用同一 owner 和事务基线；
  TEXT 输入版本、表单草稿版本、应用上下文版本、UI accepted 版本及原生焦点身份不可互换。
- 未登记 kind/property/action、未知/退休 instance/owner、错误参数、越界、超预算、循环组合、
  stale version/endpoint/plan/digest、readonly 或 unavailable 均按端点实际原因拒绝。
  拒绝保留旧 accepted 界面与已存在业务值/草稿；不通过客户端重试、换 owner 或改版本刷成成功。
- 校验非法的中间草稿可以保留、显示错误并继续修正；Apply 拒绝不能改已应用值。
  只读/禁用、可编辑/校验合法、运输成功/业务接受是不同事实。
- 提交回执或 `candidate_pending` 不是完成。沿同一票据观察终态，再读 owner、accepted 结构和窗口反馈。
  部分客户端会在业务 `APPLIED false` 时正常 exit0；须核 typed applied/reason，不能只看退出码。
- 文档保存空路径拒绝 `ui_document_path_empty`，另存到已存在的其他目标拒绝
  `ui_document_save_as_target_exists`，外改冲突拒绝 `ui_document_save_conflict` 并保留外部字节。
  关闭沿公共 guard 结算在途票据与保存/放弃/取消，失败后可继续编辑。

## 当前证据边界

本页描述候选的公共契约，不对本轮尚未完成的 SDK、独立消费者、VoiceOver 或固定普通负载测量给结论。
AX 查询、AXPress、普通键盘、实际 VO 读出和模型公开调用各标明来源；它们不能互相代证。
accepted/submitted、GPU completed、实际 present 和人已看见也分别记录。
旧版本已验子集继续按原件使用，旧失败与未知项保留，未验证平台/完整 IME/严格性能不因导出成功而通过。
运行时规则修改、删字段与迁移引擎、递归通用脚本/完整源码热重载及出版排版不在本子集。
v1 已完成真实 1 GiB 文稿编辑，整篇跨文稿复制粘贴最高干净往返档为 128 MiB，
1 GiB 整篇跨稿未测。详见 [性能与容量基线](MACOS_PERFORMANCE_BASELINE.md)。

导出包根 `README.md`、候选说明和 manifest 记录实际包身份与最短启动方法。
独立应用需从该包公开创建器建项，两个 path 依赖和运行器只指向该 SDK；
不得从作者 checkout 补取 native、客户端或私有宿主类。
