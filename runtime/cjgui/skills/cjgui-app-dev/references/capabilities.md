# 能力定位与检索

从当前应用依赖查询；未建项时使用用户明确选定的框架包。
脚本直接读该版本文件，不联网、不使用另一份固定 API 数据库，也不修改 SDK。

```sh
python3 "$SKILL/scripts/lookup.py" --app "$APP" --query "工作会话保存" --query "文本输入事件"
python3 "$SKILL/scripts/lookup.py" --framework "$FRAMEWORK" --query "CjguiComposableUiController" --max-results 2
```

每个独立意图/符号使用一个 `--query`；默认每项 3 个结果。中文使用原短语和双字片段召回，
同一短语按覆盖的字符位置计分，重叠片段不重复加分；精确符号和相关公开声明仍优先定位。
路由只帮助定位文件，不让总标题压过具体命中段落；同一文档可返回多个相关段落。
结果有实际路径、行号、文件 SHA 和短片段。`snippet_scope` 标明声明头或段落，
`snippet_truncated` 仅表示这段内容被 12 行/1600 字符上限截断；文件前后还有上下文另用 has_more_context_before/after 表示。
这是文本定位，非仓颉语义解析或“可直接调用”的保证；阅读对应类/函数的完整签名与同版契约后使用。
结果没有当前运行或编译验证；文件更新后下一次查询即读取新内容，不按日期沿用旧答案。
多条 CJGUI 依赖时脚本拒绝任选一个；按 identify 的来源报告和实际构建选择包。
`coverage` 报告实际搜索到的文档/源码数量及 templates 是否存在；根指南或模板缺失会主动提示，
不依赖查询是否触发主题路由。每项 `routes_not_present` 另列缺少的相关路由文档。
`found` 仅表示找到了声明或文档文本，即使同时缺指南/模板也会返回；不表示包的开发资料完整。
只有 src 的 captured 包仍可查询声明，但缺少契约/示例会明确提示；不能静默拿另一版文档补成当前包已交付。

| 任务 | 同版公开入口/查询词 |
| --- | --- |
| 新建简单本地工具 | `templates/macos_application/ui_only`；创建器 `ui-only` |
| 字段、事件、controller | `FIELD_CONTROLS.md`；查询具体字段构造器、`CjguiComposableUiController`、`TEXT_CHANGED`、`INTEGER_CHANGED` |
| 布局、窄窗、滚动 | `LAYOUT_PRIMITIVES.md`；`contentBounds`、`growY`、`CjguiComposableUiScrollViewport` |
| 下半截空白、填满工作区 | 先看[余量分配](layout-theme.md#工作区的剩余空间)，再查同版 `LAYOUT_PRIMITIVES.md`；不要只看到 `growY` 声明就全树加 grow |
| 主题、角色和交互态 | `STYLE_ROLES.md`；`CjguiComposableUiTheme`、`boundStyle` |
| 辉光、阴影 | 查询 `辉光` / `CjguiComposableUiShadowStyle` / `CjguiComposableUiEffectGroup`，读同版 `README.md` 的绘制边界 |
| 粒子、矢量图形 | 查询 `粒子` / `CjguiComposableUiVectorGeometry` / `cjguiComposableVectorGraphic`；图形入口不等于粒子系统已交付 |
| 动画与过渡 | 查询 `动画` / `CjguiComposableUiAnimationDriver` / `advanceAnimations`；再核同平台宿主的驱动与生命周期 |
| 本地工作会话保存 | `templates/macos_application/ui_only/WORK_SESSION.md`；`CjguiComposableUiWorkSession` |
| 同 owner 的手写/生成投影 | `templates/macos_application/mixed_form/README.md`；`shared_operation_core/GENERATED_EDITING.md` |
| 窗口/打包配置 | `MACOS_APPLICATION_HOST.md`；`CjguiMacosApplicationWindowConfiguration`，生成应用根的 `cjgui_macos_app.sh` |
| 观察布局与状态 | `LAYOUT_PRIMITIVES.md`；`diagnosticSnapshot`；按同版 command-surface/mixed-form 示例接 Inspector |

### 判断能力缺口前

把需求拆成可复用机制，再查实际依赖中的公开入口、组合配方和平台接入。
例如动效要分别核图形、绘制样式、时间推进与隐藏/恢复；自适应工作区要核可用区域、
余量分配、内容测量与滚动。查询没有命中时换精确符号并读同版说明，不直接宣称框架不支持。

- 找得到并能组合：优先正常消费；反复难接则反馈配方、默认值或诊断的易用性。
- 公开入口有、当前平台或冻结包未接：保留实际编译/运行身份，归到版本或平台接入，不能拿主树源码当包内能力。
- 合理声明违反同版契约：保存最小反例，再归框架缺陷；相似截图不足以证明共同根因。
- 缺少必要公开机制：记录合理需求与已查路径，作为能力缺口，不直接另造整套引擎。

源码命中不能证明目标场景流畅、跨平台同版或已具备完整方案。HIG/ArkUI 可帮助选择表现与交互，
不替代 CJGUI 自己的布局/状态契约和实际验证。

### 只读界面发现（纯手写应用也能被外部看见）

`GET_UI_STRUCTURE`：授权客户端读窗口**已提交**场景的逐节点事实
（`nodeId|kind|semanticId|label|value|fieldId|action|operation|…|x,y,w,h`），
手写与生成界面同一条路径，不需要注册生成提供者。

- 宿主启用：`connection.enableUiStructureRead(window)`（窗口自身实现
  `CjguiSharedOperationUiStructureProvider`；与 `enableWindowProgressReads` 同型）。
- 应用授权：在 `CjguiSharedOperationExternalAuthorization` 的作用域里加
  `CjguiSharedOperationExternalActionScope("GET_UI_STRUCTURE", ids, true)`；
  它和 `GET_CONTEXT` 一样是**只读端点**，不需要对应业务动作（框架对这两个名字放行）。
- 未启用提供者时具名回 `ui_structure_unavailable`，不回空结构。
- 备注：作用是"被发现"，不是"被授权写"——动作调用仍按各自作用域。

### 内建控件要显式声明主题才跟随深浅

未声明主题时，内建控件的默认配色是**浅色常量**（深色应用里会出现白底按钮/浅灰轨道）：

- 选择组：`CjguiSelect.declare(value, theme: Some(theme))` → `CjguiChoiceGroupStyleTheme.fromTheme(theme)`；
  `segmentedNode()/radioGroupNode()` 的解析顺序是 `style → declaredTheme → 默认浅色`。
- 滑块：`cjguiComposableSlider(..., appearance: CjguiComposableUiSliderAppearance.fromTheme(theme))`
  （track = `card.border`、fill = `primaryAction.background`、thumb = `heading.textColor`）；
  滑块**容器背景**也要自己按深浅分支，别写死。
- 表格：子节点 id 由 `gridNodeId` 顺序派生，同场景其它节点要避开这段区间（见 `layout-theme.md`）。

### 滑块拖动的捕获语义（平台差异）

节点内拖动、**拖出节点后继续拖动**、以及到两端夹取，在鸿蒙上都成立：渲染器按按下节点的身份
路由 MOVE/END（`kGesturePointerDrag`），核心滑块无意图时用 `cjguiSliderValueForPointer` 回退。
可选的高精度路径要求控制器实现 `CjguiComposableUiPointerCaptureVersionProvider` +
`CjguiComposableUiSliderCaptureProvider`（返回 `CjguiComposableUiSliderCaptureMapping`），
并由宿主提供**逐事件精确几何**（`pointerGeometryAccepted`）、坐标生命周期与**已消费指针 FIFO**。
鸿蒙适配层已有几何 sideband 与坐标生命周期；FIFO 与 `gestureEpoch` 门槛在 2026-11-11 的候选里已接线，
但设备实测 **`sliderCaptureIntent` 仍未产生**（具名 RED：两 provider 已接仍 `intent=0`）——
剩余准入在 `freezeMacTextCaptureTarget` 的视觉几何/裁剪/已接受 binding 等 sidecar 合同，
**不要**按“只差 opt-in”理解；不实现这两个接口时按无 intent 功能路径工作（普通拖动、拖出、夹取均已验证）。

路径相对实际 `FRAMEWORK`，旧包可能缺少入口；查询未命中时先缩短关键词或用精确符号，
再读相关同版文档/模板。当前搜索只覆盖根公开 Markdown、templates、shared_operation_core 文档及 `src` 声明文本，
不遍历 native、测试、历史或平台副本；因此未命中不证明框架不支持。
没有脚本执行能力时按此表直接查对应文件。缺少可用声明/契约才做有界验证并保留查询缺口，避免反复猜测。
