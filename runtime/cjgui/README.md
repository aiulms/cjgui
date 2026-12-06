# CJGUI runtime 与样例

更新：2026-12-05。状态：[ACTIVE_DIRECTION.md](ACTIVE_DIRECTION.md)。本页说明已有 API 与使用入口，不另定义项目定位、架构或当前任务；规范归属见[文档导航](../../docs/README.md)。
仓颉包当前名为 cjgui，版本 0.0.0，输出 static。首版候选的 `supported` 清单按
`additive_only` 承诺源码向后兼容；不宣布正式版本号、stable 或二进制 ABI。

## 首版候选公共 API（0.0.0）

唯一事实源是本目录的 [public_api_stability.json](public_api_stability.json)；
生成文档为 [PUBLIC_API.md](PUBLIC_API.md)，由 `scripts/check_public_api.py write-doc`
产出，不手改。当前 format 1 清单共 632 项，其中 383 个 `supported`（顶层 351、成员 32）和
249 个 `experimental`；清单外公共符号默认 `experimental`，`Internal` 与 macOS
不可用符号不进入 `supported`。兼容规则为 `additive_only`，`abi_promise` 为 `none`。
下文各节的仓颉 API 按清单逐项分级。类型的兼容范围以已登记的声明和成员签名为准。

- `supported` 在同一首版候选线内不改名、不删除，不改既有参数的顺序、类型、是否必填
  和默认值语义；允许新增符号、新增重载和新增可选命名参数。
- 枚举新增或删除取值会破坏使用方的穷举匹配，按不兼容变更处理。
- 需要移除或破坏性变更时，先标 `deprecated` 并写入
  [preview/RELEASE-NOTES.md](preview/RELEASE-NOTES.md)，至少保留一个候选周期。
- 清单覆盖顶层声明与成员声明；成员按 `owner.member` / `owner.init` 登记，
  `init` 保留全部公开重载。逐项签名见 [PUBLIC_API.md](PUBLIC_API.md)。

### supported 范围索引

| 范围 | supported 数 | 代表入口 |
| --- | ---: | --- |
| host | 15 | `CjguiMacosApplicationHost`、`CjguiMacosApplication`、`cjguiCreatePlatformApplicationHost` |
| layout | 154 | `CjguiComposableUiWindow`、`CjguiComposableUiStyle`、`cjguiComposableScrollArea`、`cjguiComposableVirtualList` |
| fields | 20 | `CjguiSharedFormFieldDescriptor`、`CjguiNumericStepper`、`CjguiSelect`、`CjguiTooltip` |
| commands | 13 | `CjguiComposableUiCommand`、`CjguiCommandPalette`、`CjguiContextCommandMenu` |
| identity | 4 | `CjguiComposableUiIdentity`、`CjguiComposableUiNodeReference` |
| business | 35 | `CjguiSharedOperationWindowProjection`、`CjguiSharedOperationExternalConnection` |
| document | 28 | `CjguiTextSession`、`CjguiUiDocumentWorkspace`、`CjguiGeneratedUiDocumentSession` |
| generated | 32 | `CjguiGeneratedUiCapabilityCatalog`、`CjguiGeneratedUiWindowRegion`、`CjguiGeneratedUiFormBinding` |
| collection | 40 | `CjguiGeneratedCollectionView`、`CjguiComposableUiCollectionSelection`、`CjguiCompositeComponentFactory` |
| visual_effects | 8 | 见下节三组视觉入口 |
| visual_animation | 18 | 见下节三组视觉入口 |
| visual_vector | 16 | 见下节三组视觉入口 |
| 合计 | 383 | 顶层 351 项、成员 32 项 |

完整入口名称与逐项签名见 [PUBLIC_API.md](PUBLIC_API.md)；
[候选子集](preview/MACOS_CANDIDATE_SUBSET.md) 按清单原样列出全部 351 个顶层和
32 个成员入口（23 个视觉成员、7 个 F6 宿主/事件/节点生命周期成员和 2 个 Wave 14 关闭成员）。

### 三组视觉入口（§3F）

三组入口共 42 项（特效 8、动画 18、矢量图形 16）已列入 `supported` 供签名检查。
F6 包外状态卡的自动窗口证据记录 19/19 项断言通过（渐变、裁剪投影、折线、
填充/描边多边形、缩放命中、tween 重定目标与减少动态效果）。人工观察仍待完成，
正式签核由包外验证账本按最终导出身份登记。完整限制与源码位置见 [PUBLIC_API.md](PUBLIC_API.md)
和[候选子集](preview/MACOS_CANDIDATE_SUBSET.md)。

- 特效 8 项：`CjguiComposableUiLinearGradient`、`CjguiComposableUiLinearGradient.init`、
  `CjguiComposableUiGradientStop`、`CjguiComposableUiGradientStop.init`、
  `CjguiComposableUiShadowStyle`、`CjguiComposableUiShadowStyle.init`、
  `CjguiComposableUiColor.init`、`CjguiComposableUiStyle.init`。容器用
  `clipsContent`/`cornerRadius` 裁剪时，验收同时看「裁剪容器内子节点外投影」：
  容器内保留子节点投影，容器边界外按裁剪链裁掉子节点外投影。
- 动画 18 项：`CjguiComposableUiWindow.animateNodeTranslation`、
  `CjguiComposableUiWindow.animatedNodeTranslation`、`CjguiComposableUiWindow.needsAnimationTick`、
  `CjguiComposableUiWindow.setReduceMotionEnabled`、`CjguiComposableUiWindow.reduceMotionEnabled`、
  `CjguiComposableUiAnimationSpec`、`CjguiComposableUiAnimationSpec.tween`、
  `CjguiComposableUiAnimationSpec.spring`、`CjguiComposableUiAnimationEasing`、
  `CjguiComposableUiPositionStatus`、`CjguiComposableUiReduceMotion`、
  `CjguiComposableUiReduceMotion.isEnabled`、`CjguiComposableUiPositionValue`、
  `CjguiComposableUiPositionStatus.target`、`CjguiComposableUiPositionStatus.presented`、
  `CjguiComposableUiPositionStatus.active`、`CjguiComposableUiPositionValue.x`、
  `CjguiComposableUiPositionValue.y`。
- 矢量图形 16 项：`cjguiComposableVectorGraphic`、`CjguiComposableUiVectorGeometry`、
  `CjguiComposableUiVectorGeometry.polyline`、`CjguiComposableUiVectorGeometry.simplePolygon`、
  `CjguiComposableUiVectorPoint`、`CjguiComposableUiVectorPoint.init`、
  `CjguiComposableUiVectorColor`、`CjguiComposableUiVectorColor.init`、
  `CjguiComposableUiVectorPaint`、`CjguiComposableUiVectorPaint.init`、
  `CJGUI_COMPOSABLE_UI_VECTOR_CAP_BUTT`、`CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND`、
  `CJGUI_COMPOSABLE_UI_VECTOR_CAP_SQUARE`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_MITER`、
  `CJGUI_COMPOSABLE_UI_VECTOR_JOIN_BEVEL`、`CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND`。
  F6 放大后点原范围之外的新增几何区域并核同一业务状态，再点外接框内的几何外空白
  并核状态保持。

F6 状态卡使用的 7 个宿主/事件/节点生命周期成员——`CjguiComposableUiEvent.eventKind`、
`CjguiComposableUiNode.add`、`CjguiMacosApplicationHost.close`、
`CjguiMacosApplicationHost.isOpen`、`CjguiMacosApplicationHost.pumpOneTurn`、
`CjguiMacosApplicationHost.start`、`CjguiMacosApplicationHost.window`——也登记为
`supported`。Wave 14 增补 `CjguiMacosApplicationHost.requestClose` 和
`CjguiComposableUiWindow.consumeApplicationExitRequest`，支持本地关闭决策和单次消费应用退出请求。

### 性能、容量与随包交付

历史 r32/r43/r55/r70/r72 原数及版本终点见
[macOS 性能与容量基线](preview/MACOS_PERFORMANCE_BASELINE.md)。
v1 的首页滚动资源已通过两进程各 19/19 篇笔记的固定负载验证。受改动影响的首页资源、
首次切窄和 16/32 ms 交互待合流复测。真实 1 GiB 文稿编辑已在 v1 完成：原稿 1,073,741,824 B（SHA-256
`5a12178877d7fd4f8335e873b582075b6ab8b4810a66b91fd1224463c7905283`），用
PharosMarkR73（可执行文件 SHA-256 `e84fff6c…f47e`）完成首/中/尾编辑、跨块替换、
撤销/重做、保存、退出和新进程重开续写；首存 1,073,741,333 B
`3e7d997e…f59f`，二存 1,073,741,336 B `9638e09e…ab54`。整篇跨稿复制粘贴的
最高干净往返档为 128 MiB（32 MiB 与 128 MiB 均完成），1 GiB 整篇跨稿未测，
不以历史轮次代替当前候选结果。

导出包根包含 `PUBLIC-API.json`、`PUBLIC-API.md`、`RELEASE-NOTES.md` 和
`MACOS-PERFORMANCE-BASELINE.md`；`check_public_api.py` 随包进入
`framework/cjgui/scripts/`。清单、文档和扫描脚本都进入 format-2
source-lock/source-manifest 的交付闭包。包内复核：

```sh
python3 framework/cjgui/scripts/check_public_api.py check   --root framework/cjgui --stability PUBLIC-API.json
```

## 从 SDK 开始

本包提供一个源码 SDK，而不是五份历史补丁：`scripts/export_framework_preview.sh DEST
--profile full` 导出后，包根 README 给出创建、构建、运行与公开编辑命令。普通开发者
可以从三种入口开始，共用同一个宿主和 runner：

1. **只写 UI**：`scripts/create_macos_application.sh ui-only DEST`，只使用手写组件树。
2. **手写外壳 + 运行时开放区域**：`scripts/create_macos_application.sh mixed-form DEST`；
   `cd DEST && ./run.sh` 启动后应用打印
   `CJGUI_MIXED_FORM_READY DESCRIPTOR_PATH <path>`，外部客户端用这个描述符发现能力、
   预览/提交/查询，不需要私有脚本或打印 owner 数字。空生成区可直接
   `client.py DESCRIPTOR generate` 得到普通布局、字段、Select、图片和两个 owner 的运行时组合。
3. **从已保存界面文档启动**：先 `ui-export` 得到 `cjgui.ui-document` v1，再
   `./run.sh --ui-document PATH`；应用在当前 catalog 上重新校验并走原候选事务，
   坏文件/缺声明/摘要不符会具名拒绝并保留默认界面。`ui-import` 也接受尚未有节点的
   生成区（`STRUCTURE 0`），因此新会话可以直接载入首个界面文档。
   规则集消费者用 `consumers/rule_set_window_app/run.sh --open FILE --ui-document UI_FILE`
   分别重开业务文件和界面文件。

mixed 与 rules 的正常窗口还各自提供同一套可见命令：保存界面、预览载入、确认载入、
取消预览、恢复已存界面；保存只导出已接受结构，预览列出将改的定义/节点，
确认复用该预览的基线与 CAS，恢复重读文件而不是重放旧 ticket。业务草稿和 Apply/Cancel
始终留在原 owner，界面文档操作不会暗中应用或还原它们。两个消费者的界面文件区都提供
路径输入、“打开界面”和“界面另存”，无需启动参数即可使用：空路径保存具名拒绝
`ui_document_path_empty`；打开只形成一次预览，确认后才切换文件关联；另存到新文件
使用不覆盖发布，当前文件走与保存相同的冲突检查，其他已存在目标具名拒绝
`ui_document_save_as_target_exists`；外部改过当前文件时，“保存界面”具名报
`ui_document_save_conflict` 并保留外部字节，可先重新预览或另存。merge 保留了磁盘上
没有的定义时，界面仍显示未保存，需要显式保存完整结构；无变化文件预览后确认只采用
文件关联，不提交候选。CLI 从已有文件建立启动基线时，保存观察记录的是实际读入文件的
结构摘要，而不是重新编码后的摘要，因此原文件可直接保存而不误报冲突。

启动载入也由同一个公共 session 持有：CjguiUiDocumentWorkspace.beginStartup(path,
policy: REPLACE) 校验文件并最多提交一次；普通事件循环调用既有 finish()，关闭继续
使用 CjguiUiDocumentCloseGuard。startupPending() 和 startupResult() 读取该操作的
准确结果，关闭先结算也不会丢失终态。底层等价入口为 session 的
beginStartup(surface, path, policy: ...)、startupPending(surface)、startupResult(surface)；
既有 manual/scoped 构造器及预览/确认入口保持兼容。工作区和会话类型以清单登记的
`supported` 声明为准，未登记的成员为 `experimental`。正常窗口接入范围为
macOS Rules 和 mixed-form。

结果保留 token/path/version/fileDigest/startup；未提交的版本为 -1，文件摘要来自实际
读入字节，不能用当前 accepted 摘要反推。UNKNOWN、错误票据及预算耗尽保持未完成；
接受后又变更、被替换或拒绝不采用旧基线；忙时拒绝新的启动，不接管交互操作。应用
只提供原业务 owner、region、工作区 scope/路径、默认生成条件、命令位置和业务关闭
决定，无需另存启动票据、版本下界或在关闭回调再实现一套采用逻辑。

同一窗口可挂载多个独立文档工作区：每个 scoped 工作区的命令 id、语义 id 和节点身份都由
其 canonical scope 派生，不使用私有数字池；重建、换位或显示文本相同的两个 scope 不会串写。
生成集合的具体行在每次区域挂载时按区域根 scope 重定位身份，因此同一 app 级行声明可在
两个区域各自出现。公共命令投影直接读取真实 session 的可用状态；未知、别域和已退休命令
按原路由拒绝，不把命令 id 猜成另一个工作区。

两个消费者都把界面文档结算组合进既有 `requestWindowClose`：系统关闭按钮、⌘W 和⌘Q
共用同一结果。无未保存界面、无预览/在途票据时继续原业务关闭策略；未保存时显示
“保存界面 / 放弃本次界面改动并关闭 / 取消关闭”，保存界面不 Apply/保存业务草稿，
放弃界面不改业务内容；在途票据拒绝退出并等待原结算，取消后可继续编辑。多个工作区
全部检查后才进入业务策略，提示经既有刷新立即可见。Python 的 `ui-export`/
`ui-import`/`ui-apply` 与窗口命令消费同一格式；导入计划按 JSON 类型严格解析，
端点、accepted 版本/完整摘要、目录和 REMOVE 任一不符即具名拒绝。
`CjguiGeneratedUiDocumentSession` 类型声明为 `supported`，会话语义见
[GENERATED_EDITING.md](shared_operation_core/GENERATED_EDITING.md#窗口内界面文档会话experimental)。

可选的会话内界面历史使用 `CjguiUiDocumentHistoryPolicy` 和
`CjguiUiDocumentHistoryAccess`，两项类型声明均为 `supported`。给同一 session 传
`historyPolicy: Some(CjguiUiDocumentHistoryPolicy())`，workspace 增加“撤销界面 / 重做界面”
及公开同路请求。默认 32 个完整接受点/2 MiB，按数量和 UTF-8 序列化字节独立裁剪；
版本始终单调，只有准确票据终态与当前完整 digest 相符才移动历史。业务 owner、文件保存
基线和现有正文 Cmd-Z 各守原协议；不传策略的旧消费者保持关闭。mixed 与 Rules 共用
`CjguiUiDocumentHistoryAccess` 接通。协议 2 / Surface 1.0 将会话历史作为可选扩展，
`UI_DOCUMENT_HISTORY` 仍报告 `stability=experimental`，旧端缺失事实保持未知。
详见 [公共编辑工具](shared_operation_core/GENERATED_EDITING.md#optional-ui-document-undoredo-experimental)。

一条最小公开链（在 `shared_operation_core/` 下，路径换成应用打印的描述符）：

```sh
python3 cjgui_generated_edit.py DESCRIPTOR show
python3 cjgui_generated_edit.py DESCRIPTOR preview plan.json --save-plan plan.saved.json
python3 cjgui_generated_edit.py DESCRIPTOR apply plan.saved.json --save-receipt receipt.json
python3 cjgui_generated_edit.py DESCRIPTOR status receipt.json
python3 cjgui_generated_edit.py DESCRIPTOR ui-export interface.json
python3 cjgui_generated_edit.py DESCRIPTOR ui-import interface.json --save-import-plan import.json
python3 cjgui_generated_edit.py DESCRIPTOR ui-apply import.json
```

一个候选可以同时新增/替换多个组合定义（数量与总元素/模板/字节上限由端点发布的
`COMPOSITION_BUDGET` 决定），未提及的定义保留，`COMPOSITION_REMOVE` 显式删除；
任一错误整批零发布。旧端点没有该事实时客户端仍按单定义处理。
支持范围与未完成项以 [ACTIVE_DIRECTION.md](ACTIVE_DIRECTION.md) 和本包 RESULT 为准；
完整编辑语义见 [GENERATED_EDITING.md](shared_operation_core/GENERATED_EDITING.md)。

## 当前目录

- src/：runtime、窗口投影和 demo_support；部分旧模块仍是摘要模型，需读源码确认。
- shared_operation_core/：不链接 renderer/AppKit/Metal 的普通 core 包，包含通用契约、socket transport、列表消费者和公开客户端。
- native/：平台桥接与 AppKit/Metal 自绘后端；原生接口内部使用，普通应用经公开仓颉宿主/组件入口消费。
- demo/：程序化状态/harness 样例，目前不能当作窗口应用。
- examples/shared_operation_window_app/：正常启动的 macOS 共同操作窗口；人类窗口输入和受授权的本地外部操作进入同一列表。
- examples/shared_operation_second_consumer/：只消费 core 的列表命令行消费者，使用不同数据和授权范围。
- examples/backup_rule_config_consumer/：不同领域的无窗口配置消费者，含消费者专属字段和动作。
- examples/rule_set_application/：纯仓颉、多记录、稳定 ID、草稿/撤销和版本化本地规则集文件领域。
- examples/rule_set_window_app/：普通 macOS bundle 消费者，组合通用列表/详情窗口；`zsh run.sh --build-only` 只构建并签名，不构成 GUI 验收。
- examples/rule_set_second_consumer/：不依赖 renderer 的独立规则集消费者，真实 socket 验收动态创建、草稿应用和有界变化读取。
- probe/：针对性探针，不是正常库消费的替代品。
- native/scripts/：相关验证入口。

## 定义可组合窗口

当前是通用主链初版；清单外的入口仍为 experimental，清单内的 `supported` 入口按首版候选的源码兼容规则。文字/资源、多行文档、通用鼠标选择、键盘焦点/动作与动态绑定生命周期已有针对性实现和当前窗口验证；完整边界见 [ACTIVE_DIRECTION.md](ACTIVE_DIRECTION.md)。

普通 macOS app 不再复制 sample launcher、native 编译或 bundle 过程；请用
[macOS 应用宿主](MACOS_APPLICATION_HOST.md) 的
`CjguiMacosApplicationHost`、`cjgui_macos_app.sh` 与统一 runner。两个现有窗口
消费者是这个入口的兼容实例，而非新应用的 native 依赖。

开发分发可用 `scripts/export_framework_preview.sh DESTINATION --profile macos-dev`，在包根README完成创建／运行；默认full保留原可选消费者，见[宿主与预览](MACOS_APPLICATION_HOST.md#创建与本地源码预览)。

只读文字的多字体、字号与颜色使用同一 `textStyleRuns` 声明；macOS 的自然测量、换行、限行省略和生成 label 接入见[公共多样式文本](STYLED_TEXT.md)。`mixed-form --styled-text` 的手写与公开生成区读取同一应用资源定义。

新建应用优先使用 `scripts/create_macos_application.sh ui-only|command-surface|collaboration|mixed-form`；需要在临时目录证明
没有隐式连接当前工作区时，使用 `scripts/export_framework_preview.sh` 导出源码预览后再创建。runner 的
`source_origin`/`resource_origin` 日志用于核对实际预览来源；验证时清除继承的
`CJGUI_NATIVE_SOURCE_DIR`，但不删除开发者的显式覆盖能力。完整的工具链选择、路径依赖、资源和预览边界见
[macOS 应用宿主](MACOS_APPLICATION_HOST.md)。

`src/composable_ui.cj` 与 `src/composable_ui_window.cj` 提供组件和窗口入口。
应用在仓颉中构造纵向/横向容器、文字、按钮、文本/整数/布尔
编辑器和滚动区，并为节点提供稳定 `nodeId`、资源 ID、动作名及样式；布局器
一次计算的 bounds/clip 同时供 Metal 矩形、命中、焦点、无障碍和事件版本校验
使用。原生层只接收这一份通用场景，不能增加领域字段或页面排列分支。

一个普通窗口消费者实现 `CjguiComposableUiController`：

1. `buildUi()` 从领域快照构造组件树；当前公开消费主要在仓颉代码中声明
   页面顺序、分组、间距、颜色和动作。这描述当前入口，不限定界面只能手写。
2. `uiSceneVersion()` 是全部渲染可见声明的廉价失效提示，而不只是领域内容版本：内容、
   树层级、样式、资源和本地 UI 状态变化都必须推进它；窗口另行分配投影身份，并在同一已显示快照上
   清空 FIFO 后才重投影。事件以节点 ID（数组 index 仅作诊断）和投影身份解析；
   原目标已经移除时调用 `rejectUiEvent()` 显示未应用原因，而不是重定向输入。
3. `applyUiEvent()` 把稳定节点的资源/动作交给已有领域入口，不在窗口或 native
   层保存业务真相；`rejectUiEvent()` 显示失效目标；`requestWindowClose()` 保留领域的关闭决策。

输入节点的有效目标是 `nodeId`、`resourceId`、节点种类与投影版本的组合。正常同对象刷新保留
正在进行的本地编辑；删节点、换绑资源/类型、禁用或转为只读会拒绝旧事件。Tab/Shift-Tab 遍历
文本、按钮与布尔节点；Space/Return 激活按钮或切换布尔值。`cjguiComposableMultilineTextInput`
默认把 Tab 用作导航，只有显式 `tabInsertsText: true` 才插入制表符。单行 TEXT/INTEGER 的
Return 由系统输入代理消费，不插入换行也不结束编辑；多行保留系统换行插入。系统组字进行中的
Enter/Esc 仍由文本服务处理，不把组合确认当作普通单行回车。新增 Return 分支已有代理级测试；
当前版本在真实窗口中按 Return 后、不重新聚焦继续输入的行为尚未验收。窗口可用
`bindCommand("save"|"undo"|"redo", nodeId)` 把 Command 快捷键映射到已有语义按钮，而非向
native 写业务规则。

### macOS 系统全屏与窗口事实

`CjguiMacosApplication` 和 `CjguiMacosApplicationHost` 的类型声明为 `supported`。
本节的全屏方法和 `CjguiMacosApplicationWindowState` 未登记，按 `experimental` 处理。

`CjguiMacosApplication.requestFullScreen(identifier, enabled)`只接受本应用仍存活的窗口身份／代次；
`true` 表示请求已受理。随后通过 `windowState(identifier)` 读取系统的实际进入／退出结果，
不要把受理结果写成“已经全屏”。单窗 `CjguiMacosApplicationHost` 提供同名的
`requestFullScreen(enabled)` 与 `windowState()`。

`CjguiMacosApplicationWindowState` 包含 `isFullScreen`、进入／退出中的标志、`isMinimized`、
`isVisible`、内容点尺寸、drawable 像素尺寸、`stateRevision` 和具名的 `fullScreenFailure`。
它由实际 AppKit 生命周期及窗口事实发布，系统绿钮和应用命令共用该路径；
读取复用既有按代次保护的 viewport 快照，不同步派发到主线程，也不暴露原生对象。
相同目标的重复请求幂等，相反方向的在途请求、最小化中的请求及已退休窗口会拒绝。
最小化／恢复继续使用系统窗口控件；本接口不建立另一套窗口或业务状态。
本轮只接 macOS，其他平台未新增全屏适配，不据此声明跨平台可用。

### accepted 文字位置、选择恢复与上下文菜单

`CjguiTextSession` 和 `CjguiComposableUiContextMenuRequestHandler` 的类型声明为
`supported`。`CjguiAcceptedTextPosition` 和 `cjguiComposableContextMenuLayer` 为 `experimental`。

窗口 hit/caret/水平/垂直导航共用 accepted 排版中的 `CjguiAcceptedTextPosition`，以 layout lease/stop ID 保留真实行及 primary/alternate 分支；byte+affinity 为兼容投影。重新排版使旧位置失效，查询失败须按具名结果处理。应用完成 SourceMap 转换后，使用窗口 `freezeAcceptedSelection`／`commitAcceptedSelection`提交完整票与源／代理范围；选择在精确 native 安装和 session 提交后一次发布。

模式切换或代理重建使用 `requestAcceptedSelectionRestore`／`requestTextSelectionRestore`及 `selectionRestoreState`。请求由框架持有，首次拒绝保留待办，安装确认才终结；同语义菜单关闭保留待安装映射，新用户选择／换绑会使旧请求失效。`CjguiTextSession.sourceRangeForSelectionTicket`只供准备 SourceMap 映射，不能充当输入授权或 native 安装确认。

controller 实现 `CjguiComposableUiContextMenuRequestHandler`提供内容，框架从现有事件队列生成右键请求并保持选择。用 `cjguiComposableContextMenuBounds`／`cjguiComposableContextMenuLayer`按请求点击点声明弹层，再以 `declareContextMenuCommand`／`invokeContextMenuCommand`接已有公共命令；失效目标被拒绝，Esc／外部点击关闭和焦点恢复归统一窗口机制。普通消费者见 [range_text_window_app](examples/range_text_window_app/src/main.cj)；真实右键验收入口为 `native/scripts/verify_range_text_window_app_context_menu.sh`。独立位置输入验收入口为 `native/scripts/verify_range_text_window_app_position.sh`；公共单层菜单的键盘导航／确认／取消入口为 `native/scripts/verify_settings_context_menu_keyboard.sh`。

`positionWorkCounts()`提供正常构建的 process-local prepares、queries、line-builds、cache-hits；计时未启用时标 unavailable。macOS 原件与未扩展范围见 [E 最终证据](</Users/jiangxuanyang/Desktop/cangjie/artifacts/e-macos-position-20260930/evidence-index.json>)，签名／指纹见 [产品 H 最小契约](</Users/jiangxuanyang/Desktop/Pharos Mark/artifacts/e-text-position-20260929/m1-m2-overnight/README.md#h-可消费最小契约不要求-h-追逐在途文件>)；本节不承诺稳定 API 或 OHOS V1。

### 树形数据与多选

`composable_ui_tree.cj` 提供与既有虚拟列表共用的树入口，应用只实现数据来源：

    public class CatalogSource <: CjguiComposableUiTreeDataSource {
        public func childCount(parentKey: String): Int64 { ... }   // 根用 ""
        public func childAt(parentKey: String, index: Int64): CjguiComposableUiTreeNode { ... }
    }

    let projection = CjguiComposableUiTreeProjection(source)   // 构造即建一次 O(N) 索引
    let selection = CjguiComposableUiTreeSelection(projection)
    projection.setExpandedBatch(projection.groupKeys(), true)  // 一次集合修改、一次重建
    selection.click("record-12", command: true, shift: false)  // Cmd 切换；Shift 走 moveFocus(extendSelection)

    // 只物化视口+overscan：把投影接到既有固定行虚拟列表
    let listSource = CjguiComposableUiTreeListSource(projection, selection) { row, isSelected, isFocused =>
        ... // row 带真实稳定 key/depth/group/expanded，禁止从文案或 resourceId 猜 key
    }
    cjguiComposableVirtualList(nodeId, "tree", contentNodeId, listSource, listState, 30, 4, 6, style)

`CjguiComposableUiTreeSelection.snapshot()` 返回 keys/focus/anchor/选择与投影版本；窗口控件点击事件带
`modifierFlags`（AppKit 位，见 `CJGUI_UI_MODIFIER_*`），消费者据此实现普通点击/Cmd/Shift 语义。

### 虚拟卡片网格

`composable_ui_card_grid.cj` 在既有可变高度虚拟列表上按实际内容宽度排等高卡片，只物化可见行加
overscan。卡片身份是 `instanceKey + itemKey`，列数变化用 `rowKeyForItem` 映射到当前行并复用列表
`revealKey`；选择/动作仍走调用方的 `CollectionSelection` 与业务对象。身份使用可逆 hex，业务 key
上限 48 UTF-8 字节，超长明确拒绝而不哈希。用法、重排锚点和边界见
[CARD_GRID.md](CARD_GRID.md)，正常消费者见 [rule_set_window_app](examples/rule_set_window_app/src/main.cj)。

### 公共布局原语（macOS）

`composable_ui.cj` 在普通纵向/横向节点上提供 `Stack`、横向 `Wrap`、
`AspectRatio` 和 `Spacer`，复用同一布局引擎的测量、约束、复用签名、裁剪和
命中路径；生成式同名组件 `stack`/`wrap`/`aspectRatio`/`spacer` 消费同一实现。

    let tags = cjguiComposableWrap(3401, "detail-tags",
        CjguiComposableUiStyle(growX: 1, gap: 6), rowGap: 4)
    tags.add(cjguiComposableText(3402, "detail-tag-applied", "已应用 v1", tagStyle))
    tags.add(cjguiComposableText(3403, "detail-tag-draft", "草稿 v4", tagStyle))

`rule_set_window_app` 的详情头部用 `Wrap` 标签栏和 `Stack`/`AspectRatio`
图片卡（含真实编辑角标），草稿操作行用 `Spacer`。约束、示例、生成属性名、
支持范围与定向测试见 [LAYOUT_PRIMITIVES.md](LAYOUT_PRIMITIVES.md)。

### 字段控件与状态反馈（macOS）

`composable_ui_field_controls.cj` 提供公共数值步进和稳定 key 单选组，
`composable_ui_feedback.cj` 提供状态消息、内容状态和确定/忙碌进度。它们只
生成普通可组合节点：值、上下限、动作、进度总量和动作目标都由调用方提供，
不拥有业务状态、不启动定时器或任务。

    let stepper = CjguiNumericStepper.build(binding, presets: presets)
    let choice = CjguiChoiceGroup.build(nodeId, semanticId, optionsNodeId,
        options, currentValue, unmatchedNodeId)
    let status = CjguiStatusFeedback.buildMessage(nodeId, semanticId,
        chipNodeId, textNodeId, actionNodeId,
        CjguiStatusMessageSpec(CJGUI_STATUS_ERROR, "保存失败，请重试",
            actionLabel: "重试", actionName: "RETRY"))

规则集已用公共步进替换保留天数控件，用单选组表达标准/紧凑布局，并用公共
状态/内容/进度反馈呈现消息、空结果和外部状态。生成式同名复合组件复用同一
构建器；`notification_threshold_window_app` 是不同字段配置的轻量消费入口。
用法、边界和生成属性见 [FIELD_CONTROLS.md](FIELD_CONTROLS.md)。

<a id="运行时生成式接入experimental已接通公开闭环"></a>

### 运行时生成式接入

`CjguiGeneratedUiCapabilityCatalog` 等已登记的声明为 `supported`。
`CjguiGeneratedUiBindingProvider` 为 `experimental`。

应用注册能力目录（组件/属性/动作/字段 + 深度/节点/属性/字符串上限），外部经既有连接提交受限结构描述，
经校验与既有组件展开后进入同一场景接受链；字段、草稿与动作仍在原业务 owner。

    let catalog = CjguiGeneratedUiCapabilityCatalog()
    catalog.registerComponent(CjguiGeneratedUiComponentSpec("textInput", properties, false))
    catalog.registerAction(CjguiGeneratedUiActionSpec("APPLY_DRAFT", "应用草稿"))
    catalog.registerField("label")

    let holder = CjguiGeneratedUiStructureHolder(catalog)
    // App 实现 CjguiGeneratedUiBindingProvider：实时草稿/生效值、动作可执行性、
    // fieldResourceId（共享字段资源）与 fieldOperationResourceId（当前 owner 目标，无则 -1 → 输入禁用）
    let result = holder.submit(decodedCandidate, provider)   // 拒绝时保留上一份已接受结构与路由
    section.add(holder.buildAccepted(provider))

公开协议命令（客户端见 `shared_operation_core/client.py`）：

    client.py DESCRIPTOR generated-capabilities        # 能力目录（含 bounds）
    client.py DESCRIPTOR generated-structure           # 已接受结构 + 结构版本
    client.py DESCRIPTOR generated-fields              # 字段实时投影（draft/applied/错误/焦点/选区）
    client.py DESCRIPTOR generated-submit --structure-version N --payload-file candidate.txt
    client.py DESCRIPTOR tree-selection                # 共享选择快照
    client.py DESCRIPTOR tree-select --selection-version N --selection-command replace|toggle|range|select-all|clear|expand|collapse --key record-1

`generated-capabilities` 的每个字段行发布调用方需要的契约（类型、共享资源、owner 写操作、
声明约束与当前可执行性），外部调用者不需要猜字段名对应哪个操作：

    FIELD <fieldId> <editorKind> resource=<shared-resource-id> writer=<owner-operation|none> required=<0|1> min=<n> max=<n> callable=<0|1>

`writer` 来自应用自己的字段定义（不同领域可不同，例如草稿操作或即时 owner 操作）；`required` 与
`min`/`max` 也来自同一份 `CjguiSharedFormFieldDescriptor`，手写表单、生成编辑器与外部查询读的是
同一份声明。旧的两段式 `FIELD <id>` 行已扩展为该契约行。

候选文本格式（可替换编码；值模型为契约核心，`CjguiGeneratedUiEncoding` 为薄适配）：

    GENERATED_UI_STRUCTURE 1
    NODE 0 panel vertical
    NODE 1 nameField textInput field=label
    PROPERTY 1 nameField label 生成输入框
    NODE 1 applyBtn action action=APPLY_DRAFT
    PROPERTY 1 applyBtn label 应用草稿
    END

拒绝族（每项带具体位置与原因，且保留旧界面）：unknown_component / unknown_property / duplicate_key /
unknown_action / unknown_field / max_depth_exceeded / max_nodes_exceeded / property_too_long /
structure_version_conflict / malformed_node。参见[生成契约](../../docs/core/AI_NATIVE_UI_SEMANTICS.md#运行时生成与修改界面)与
[生成式阶段方案](../../docs/plans/2026-09-19-runtime-generated-ui-milestone.md)。

公共协议版本、可用能力与证据由 `generated-capabilities` 的下列三类记录发布，旧读者会忽略这些记录。

    SURFACE version=1.0 stability=experimental compatibility=additive_only protocol=2 subset=host,layout,fields,commands,identity,generated,read_write
    SUPPORT component <kind> state=available reason=registered source=catalog_registration
    SUPPORT image_resource <key> state=available reason=registered source=catalog_registration
    SUPPORT capability window_background state=unavailable reason=window_background_not_enabled source=catalog_opt_in
    SUPPORT backend <backend> state=available reason=build_target source=platform_build
    EVIDENCE backend:<backend> state=unverified reason=delivery_evidence_not_declared

`SUPPORT` 由注册/准入的同一张表派生：只有注册成功的项才会被列出，`available` 不是自由文本的后端承诺；未列出的项是 unknown，不能当作可用。操作目录未启用的能力（例如根 `windowBackground`）会如实发布 `unavailable` 及准入原因；应用另可用 `catalog.declareSupportFact(kind, item, "fallback"|"unavailable", reason)` 声明被缩减或不可用的项，与注册表矛盾的声明会被拒绝（`available` 不可手写）。`EVIDENCE` 单独表示交付证据，默认 `unverified`；应用用 `catalog.declareDeliveryEvidence(item, state, reason)` 声明 `verified|unverified`。typed 客户端（`cjgui_generated_client.py`）提供 `capabilities().surface`、`support_for(kind, item)`、`evidence_for(item)`，`fallback`/`unavailable`/`unverified` 是彼此独立的状态。

typed 客户端对 `SURFACE` 做具名兼容检查：没有该行的旧生产方按原格式继续可读（不推断兼容等级）；同主版本的新增键保留在 `surface.extra`；未知主版本、未知 `protocol` 或未知 `compatibility` 以带原值的 `GeneratedUiError` 拒绝，不把无法读取的协议当作旧协议解析。`SURFACE` 的 `stability=experimental` 描述生成协议。仓颉符号各自的 `supported` / `experimental` 等级以清单为准。

拒绝结果保留既有 `ERROR <code>` 前缀；owner 写准入拒绝还会携带 `DETAIL_HEX`、`VERSION` 与 `TARGET` token。typed 客户端把它们解析为 `GeneratedUiRemoteError` 的 `code/detail/versions/target`，未知 code 以 `unknown=True` 原样保留。默认调用和旧响应格式保持兼容。

### 应用复合组件：同一声明、多对象、持续编辑

`CjguiCompositeComponentSpec` + `CjguiCompositeComponentFactory` 让应用把一段界面声明为一种 kind，由框架为**每个实例**分配元素身份并解析 owner 绑定；工厂只能使用框架给的身份（返回其它节点 id 会被展开审计拒绝），因此两个实例不可能共享节点或串写对象。实例的 owner 由 provider 的 instance-aware 方法解析：

    func fieldOperationResourceId(fieldId: String, instanceKey: String): Int64
    func actionOperationResourceId(actionName: String, instanceKey: String): Int64
    func draftText(fieldId: String, instanceKey: String): String
    func formFeedback(instanceKey: String): ?CjguiGeneratedUiFormFeedback

数据刷新与结构发布是两条路：同 key 同 owner 的草稿、错误、动作可用性和原因由该实例的同一反馈快照重新投影（值、`blockedReason`、`actionEnabled` 随之变化），**不提交结构、不推进结构版本**；只有真正的增删、重排、换绑才经 `submit` 候选，失败候选保留上一份已接受绑定与代次。owner 映射在候选之外漂移时（provider 已指向新对象、场景尚未接受）框架保留已接受的 owner 与值，不自动改绑，也不借另一个对象的字段。

多对象动作携带**已接受的目标与代次**：

    func executeAction(actionName: String, nodeKey: String, instanceKey: String,
        ownerTargetResourceId: Int64, instanceIncarnation: Int64): CjguiGeneratedUiActionResult

框架先校验该元素仍是解析时的同一条 accepted 绑定；provider 还必须校验自己的映射仍解析到 `ownerTargetResourceId`，否则返回 `owner_target_retired`。五参默认实现对带真实目标（`ownerTargetResourceId >= 0`）的调用**具名拒绝**（`instance_owner_target_requires_five_argument_execute`），不再丢弃 owner 后按当前 key 执行到新对象；旧单 owner（无 per-object 目标）保持原两参/三参行为。

`mixed_form` 模板是完整消费样例：两个 `presetCard` 实例（owner 6301/6302）复用原有 jobName/copies/duplex 字段与 APPLY_DRAFT/CANCEL_DRAFT 动作，`client.py` 提供 `card-read|card-set|card-apply|card-cancel|card-rebind|stale-write|lock|unlock`。一条链覆盖键盘编辑、外部置非法、键盘纠正、实际按钮 Apply/Cancel、锁定/解锁（卡片与手写预设同一规则）、外改与重排、重排后焦点与合法选区保留、显式换绑拒绝旧写入、新对象续写与正常关闭（`native/scripts/verify_reactive_generated_chain.sh`）。锁定用既有 `CjguiSharedAvailability` 通道发布与拒绝同一原因，不新增接口。设置 `CJGUI_PRINT_COUNTERS_TRACE=1` 时，模板在每次真实场景提交后打印 `region.testWorkCounts()` 的既有计数；数据刷新应表现为 builds/commits 各 +1 而 decodes/validations 不变，空闲不应出现新行。卡片文本走整值 intent，不进 owned range 会话；需要逐键会话的应用应为其 provider 显式实现范围写，而不是在卡片里复制输入状态机。

导出 SDK 并验证包外消费（`--profile macos-dev`；`--source-lock` 是路径→sha256 的 JSON，锁定本轮接受的叶子源码）：

    zsh scripts/export_framework_preview.sh /tmp/cjgui-preview --profile macos-dev --source-lock /tmp/source-lock.json
    zsh /tmp/cjgui-preview/framework/cjgui/scripts/create_macos_application.sh mixed-form /tmp/PrintPresetApp
    cd /tmp/PrintPresetApp && zsh run.sh --build-only

导出目录的 `source-manifest.json` 记录 `source_content_sha256`/`exported_content_sha256`/`source_drift`；同一 source-lock 重导出应得到相同 `exported_content_sha256`。包外工程可继续修改应用源码（例如新增卡片）并在同一 SDK 上重建运行，不需要改框架。

### 运行时生成式接入（原规划说明）

框架方向包含手写、运行时生成及混合界面。应用注册可用组件、字段与动作，外部提交受限结构描述，
经校验后进入同一 `buildUi()`/候选场景/自绘链；结构变化需与稳定身份、焦点、草稿、事件及资源生命周期
一起处理。现有动态组件基础可复用，旧 `demo/ai_generated_ui_app.cj` 的内存状态演示不能算接入完成。
参见[生成契约](../../docs/core/AI_NATIVE_UI_SEMANTICS.md#运行时生成与修改界面)与
[生成式阶段方案](../../docs/plans/2026-09-19-runtime-generated-ui-milestone.md)。是否已实施以 ACTIVE 为准；这不要求应用接模型或聊天运行时。

### 数据传输（experimental）

`cjgui_shared_operation_core` 提供纯值的
`CjguiSharedOperationTransferFormat`、`CjguiSharedOperationTransferOffer`、
`CjguiSharedOperationTransferAcceptRequest` 和
`CjguiSharedOperationTransferResult`。格式必须声明为 UTF-8 文本或应用自定义的结构化标识；payload、
格式标识和来源身份都有边界，当前单项最多 512 KiB。它们不携带 `NSPasteboard`、drag object、业务回调
或领域对象。

可组合窗口的 controller 可以额外实现
`CjguiComposableUiDataTransferProvider`：为一个稳定 `semanticId` 声明 source offer 或 target format，
并在 `applyDataTransfer(...)` 中把已重验节点的 immutable offer 交给已有领域入口。native 只暂存已接受
的格式、字节、来源标量和节点身份；scene commit 与纯 interaction repaint 都会重绑该表。复制/拖放后的
来源 metadata 只用于恢复 offer 的 source kind/identity/id，绝不是授权凭据；接收方仍须验证格式、payload、
目标和 CAS。

声明为 source/target 的非文本控件支持显式 Cmd-C、Cmd-V 及 macOS drag/drop；hover 复用既有
interaction paint。输入框仍优先保留系统文本编辑、IME 和 Cmd-A/C/X/V。没有声明的节点不会读取剪贴板，
取消、超限、格式不匹配、已失效/只读目标均不会调用领域修改。当前仅支持 copy、有界 UTF-8 文本和应用
声明的一个结构化文本格式；不支持 move/delete、文件 promise、文件/大流传输或后台剪贴板监控。

```text
zsh runtime/cjgui/native/scripts/verify_composable_data_transfer_native.sh
zsh runtime/cjgui/native/scripts/verify_composable_data_transfer_window_integration.sh
zsh runtime/cjgui/native/scripts/verify_shared_document_transfer_chain.sh
zsh runtime/cjgui/native/scripts/verify_composable_data_transfer_cross_window.sh
```

该探针真实创建 macOS 窗口，覆盖显式 copy、外部 text paste、64-byte 超限拒绝、来源 metadata 与取消无
owner event；测试会条件恢复其读到的剪贴板内容。它是受控 AppKit 验证，不等同于人工物理拖放。窗口集成
探针另覆盖 128B/4KiB/512KiB（文档总量边界）payload、队列满压力与 close 后保留收敛；文档消费者链在真实
bundle 窗口上串起外部授权调用与窗口编辑/复制粘贴；跨窗脚本以真实鼠标拖动验证同进程跨窗口 drop。
这些同样是自动化验证，不等同于人工物理输入。

### 公共整数滑块（macOS 已接入）

`cjguiComposableSlider(id, semanticId, value, minimum, maximum, step, style)` 保留原调用形式；
现在由共同布局用普通圆角矩形画轨道、填充和滑块头，原 slider 节点仍是唯一输入／AX 目标。
`appearance:` 可传 `CjguiComposableUiSliderAppearance.fromTheme(theme)` 或分别声明 track/fill/thumb
颜色、thumbDiameter、trackThickness。默认提供 hover/pressed/focused 边框，禁用时降低图形透明度。
普通手写树可直接 `layout(root, ...)`；已有用户 scoped 身份仍使用原 candidate registry。

绑定既有 INTEGER 字段时，手写和生成共享同一个入口：

```cangjie
let field = catalog.fieldFor("retentionCount").getOrThrow()
let slider = cjguiComposableFieldSlider(62, "retention-slider", field, binding,
    CjguiComposableUiStyle(fixedHeight: 32, growX: 1), step: 1)
let _ = catalog.registerComponent(cjguiGeneratedSliderComponent())
// 生成声明：kind=slider, fieldId=retentionCount；step 默认 1，且必须为正数。
```

范围、字段身份、可用性和写动作来自原 FieldSpec/provider，生成描述不能另设 minimum/maximum。
空、非法、溢出或越界整数草稿显示保留原文的只读提示，不投影成零，也不写回业务数据。
宿主 controller 的 `applyUiEvent` 将手写事件交给 region.handleFieldSliderEvent，生成事件仍走
region.handleEvent；pointerCaptureVersion 和 sliderCaptureMapping 分别转发 region 的
sliderCaptureVersion／sliderCaptureMapping。连续输入沿用原捕获凭证，映射保留已接受画面，
输出凭证单独读回原 owner；独立字段变更使旧捕获失效。NAVIGATE 仍复用原 adjustValue。

Mac AX 发布整数值／范围及增减动作。正常消费者为 [generated_collection](examples/generated_collection/README.md)
的同字段双呈现；AX API、原始键鼠与实际 VoiceOver 分别记证。共同 Cangjie 代码不依赖外部 GUI
框架，其他平台的本簇编译、绘制、输入和无障碍未验，不能据此称已支持。

### 交互状态与主题

`CjguiComposableUiInteractionStyle` 是 `CjguiComposableUiStyle` 的可选 paint 覆盖：它只接受
`background`、`border`、`textColor` 与 `borderWidth`，所以 hover 等状态不能改变 padding、尺寸、字体或
布局。组件可通过各 helper 的 `interactionStyle:` 使用它；`CjguiComposableUiTheme.beaconDark()` 和
`paperLight()` 均提供 input/primaryAction 的完整状态样式，应用仍选择自己的主题和基础 Style。

```cangjie
let theme = CjguiComposableUiTheme.beaconDark()
root.add(cjguiComposableButton(42, "publish", "发布", "PUBLISH", resourceId,
    theme.primaryAction, interactionStyle: theme.primaryActionInteraction,
    ownerInteractionState: if (isSelected) { CjguiComposableUiInteractionState.SELECTED } else { 0 }))
```

解析顺序固定为 `base → normal → selected → checked → focused → hover → pressed → disabled`；后一个
状态仅覆盖它明确给出的 paint 字段。应用只能声明 `selected`/`checked`，并且应从已有领域快照投影；
`hover`、`pressed`、`focused` 与 `disabled` 分别由窗口的命中/press/focus/`enabled` 声明推导。native
只保存短暂路由身份和最终颜色，不保存业务颜色、选择或 checked 状态。

鼠标按下先显示 press，只有在同一仍有效目标上释放才进入已有 `applyUiEvent()` 动作；移出、窗口/焦点
取消、disabled、删除、换绑或 modal 覆盖后的释放都不改写替代对象。键盘焦点使用相同 focus paint，
而 AX 语义 Press 仍直接进入同一个动作，不伪造物理鼠标序列。滑块/分隔条继续走既有 pointer capture，
文本框继续复用系统输入代理和组合态。

纯 hover/press/focus 更新会从已接受的 Cangjie layout snapshot 生成 copy-on-write paint scene；不会调用
`buildUi()`、layout 或 TextKit 测量，也不会写领域/CAS 版本。由于 native scene 与 command-menu generation
原子提交，窗口会在同一 paint generation 暂存原有命令声明；这不是菜单或业务状态的第二个 owner。主题切换
属于应用声明改变，应用须推进 `uiSceneVersion()`，因此会进行一次正常整窗投影，随后 idle 不持续重绘。

针对性受控验证：

```text
zsh runtime/cjgui/native/scripts/verify_composable_ui_interaction_style_values.sh
zsh runtime/cjgui/native/scripts/verify_composable_ui_interaction_style_native.sh
zsh runtime/cjgui/native/scripts/verify_composable_ui_interaction_style_scale.sh
```

后一个入口通过实际 native overlay 的 press lifecycle 验证 enter/press 的像素、移出取消不动作、同点释放仅
一次动作，以及纯 paint 更新的 build/layout 计数不变。它是受控 AppKit/Metal 验证，不等同于物理鼠标、
VoiceOver、系统 IME、安装/公证或发布验收。

scale 入口保留 8、128、960 个控件各 30 次跨控件 hover 的原始单调时钟样本；每项要求一次提交、恰好两个
节点 paint 更新、零 build/layout/文本测量增量。它用于检测局部更新回退，不把 `pump_ns` 解释成 GPU 完成、
物理呈现或人工输入延迟。

### 效果组与 alpha 遮罩（macOS）

`CjguiComposableUiEffectGroup` 类型声明为 `supported`。
`CjguiComposableUiLinearAlphaMask` 为 `experimental`。

`CjguiComposableUiStyle(effectGroup: Some(CjguiComposableUiEffectGroup(...)))` 把节点背景、阴影、文字、
图片、控件及其子树先按原绘制顺序合成，再对整个结果施加可选 `CjguiComposableUiLinearAlphaMask` 和组
`opacity`，最后以 `normal` 或 `multiply` 合入此前已绘制的父背景。嵌套组逐层结算；组 opacity 与每个
节点自身的 paint opacity 分开。mask 使用组布局矩形内的归一化坐标、2–4 个位置和 alpha 均为 0..1
的 stop；域外全透明，重复位置在准确采样点取最后声明的 stop。mask 只改变画面，命中、enabled、焦点、
AX 和业务 owner 继续使用原几何与身份。

手写与命名样式共用此声明；生成目录的 `effectGroup` 属性使用
`opacityPercent,mode,maskOrNone(sx,sy,ex,ey,pos:alpha|...)`，例如
`70,multiply,0,0,0,100,0:0|100:100`；wire 数值为 0..100 的整数百分比，入场后转换为归一化值。
属性缺席继承命名样式，`none` 或空字符串明确清除。非法候选
会以稳定原因和属性 path 整份拒绝，旧 accepted 场景保留。生成外部客户端、手写应用和导出预览分别见
`examples/generated_panel_consumer/`、
[`examples/adaptive_layout_public_consumer/`](examples/adaptive_layout_public_consumer/README.md) 与
`scripts/export_framework_preview.sh`。

macOS 使用非 sRGB 格式 `BGRA8Unorm`，按现有 sRGB 数值分量合成，不宣称线性光运算。组离屏目标存
预乘 RGB；`normal` 以预乘 source-over 回写，`multiply` 取组之前的父目标内容，不采样未来兄弟。
每个目标边长最多 4096 像素、面积最多 4,194,304 像素；同时最多 16 组、嵌套深度最多 4，总存活
离屏目标预算 96 MiB，含 accepted、候选和 GPU 在途代次。超限拒绝候选并保留旧场景；静态内容和仅改
组 opacity 可复用内容目标。OHOS 后端尚无此能力的 accepted snapshot，目录按
`macos:supported,ohos:unpublished_snapshot` 发布，不把公共声明当成跨平台绘制证明。

组 opacity 动画通过 `window.animateEffectGroupOpacity(identityKey, target, spec:, atTime:)` 显式启动，
`animatedEffectGroupOpacity` / `animatedEffectGroupOpacityTarget` 可读当前值和目标，
`cancelEffectGroupOpacityAnimation` 可停止并恢复 accepted 声明。它只接受当前 accepted 场景中声明了
`effectGroup` 的节点，并支持 `acceptedToken` 拒绝旧代异步请求。现有 `animateNodeOpacity` 保持节点 paint
语义，单独缩放该节点的背景、边框、文字、阴影和渐变；增加或清除中性组声明不会改变该通道的目标。
两个通道共享窗口单调时钟和调度，但分别投影：节点 paint 通道只改本节点 paint alpha，组通道只改组的
绝对 opacity，由 renderer 一次作用于该组展平后的子树。

应用内部背景模糊通过效果组的下列参数配置。仓颉 API 的等级按本节开头说明，背景模糊的
平台可用性由生成目录单列。启用时设置
`backdropBlurRadiusPoints: 1..16`（默认 `0` 关闭）和固定的
`backdropBlurFallback: "unblurred"`。生成 token 保持原三段前缀，启用时追加
`;blur=8,unblurred`；旧 token 的含义不变。首片 macOS 后端每个场景只准一个未嵌在其他
效果组内的背景模糊组；普通效果组仍可嵌套。非法半径、未知 fallback、嵌套或第二个模糊组
拒绝候选，不把它们静默当作成功。OHOS snapshot 尚未发布该能力，目录单列
`backdrop_blur=macos:experimental_supported,ohos:unpublished_snapshot`。

模糊采样的是该组在根画面 painter 顺序之前的已接受内容：以组布局矩形和继承 clip 的交集为
输出区域，向外取 Gaussian halo 后重放此前节点到私有目标，先横向后纵向滤波，最后把模糊
背景放在透明组内容之后，对整体只施加一次组 opacity/mask，再按 normal/multiply 合入现场
画面。标准差为 `radiusPoints × backingScale / 2`，离散核截到 `ceil(3σ)` 并归一化；
屏幕边缘采样 clamp 到 drawable，输出继续服从组矩形和完整圆角 clip chain。缓存依赖采样区内
此前节点的实际绘制资源、文字装饰、clear 色、drawable/scale、MSAA 和核参数；组自身内容或
后序兄弟的普通 paint 不使它失效，后序兄弟若改变整帧 MSAA 则会失效。只有 GPU 成功完成的
模糊目标可供后续帧缓存命中。前景光标不进入背景键；背景区内此前节点的光标几何进入。

当前重放要求根 clear 为不透明；透明 clear 按同一回退策略处理。前景目标、背景结果、
整帧重放目标、滤波中间目标及在途旧代同计入上述 96 MiB 效果预算。
全帧重放的尺寸/像素上限及 48 设备像素的核半径上限为首片资源边界；分配或滤波编码失败
时，以新的命令缓冲正常绘制原组但省略背景模糊，按声明的 `unblurred` 回退。该能力是应用
内部内容采样，不采样系统候选窗或其他 AppKit/window-server 覆盖物，也不是系统窗口材质。

实际呈现状态由窗口 `windowProgress()` 和公开 `GET_WINDOW_PROGRESS` 的 `WINDOW_EFFECT_*`
字段读取；生成界面的 `EFFECTS` 快照/增量节从同一次窗口进度采样得到对应 `EFFECT_*` 字段。
`REQUESTED_RADIUS_POINTS` 属当前 accepted 声明；`SUBMITTED_SCENE_VERSION`、`SUBMITTED_FRAME_INDEX`
和 `SUBMITTED_MODE` 属已 commit 的帧，`COMPLETION` 再区分 `pending/succeeded/failed`。
`SUBMITTED_MODE` 为 `none/blurred/unblurred/unavailable`，回退原因是稳定码
`empty_roi/non_opaque_clear/kernel_limit/resource_budget/allocation_failed/pipeline_unavailable/encode_failed`；
正常关闭模糊为 `not_requested`。客户端应同时核对 session、accepted scene 与提交 scene/frame，
不能把 accepted `blur=8` 当成该帧实际完成了 blur。

### 表单与选择列表组合

`cjguiComposableBoundFormField(...)` 接收已有 core 的
`CjguiSharedFormFieldDescriptor` 与 `CjguiSharedFormFieldProjection`，并生成标签、文本/整数/布尔编辑器及
可见校验提示。调用者仍提供自己的 container/editor/validation node ID、主题样式与 selected
`operationResourceId`；字段值、校验和版本继续属于领域 owner。helper 会验证 descriptor/projection 的
resource/field 对应关系，不能以不匹配的 projection 静默渲染。常见 required/range/format 错误会变成可读
文案（例如“请填写保留天数”），未知领域错误只显示通用提示而不泄漏内部错误码。

`cjguiComposableSelectableListRow(...)` 把 `CjguiComposableUiVirtualListItem` 的稳定资源、可访问标签、选中/
焦点样式和 action relation 组合为一个普通按钮节点。它不拥有列表选择；controller 仍通过 `applyUiEvent()` 调用
已有领域入口。两个 helper 写入同一节点的 `fieldId`、`operationActionName` 与 `operationResourceId`，所以人侧
编辑、AX 投影和 shared-operation 外部字段/动作关系不会各自维护一份映射。

文本事件默认严格按投影版本解析。只有紧接一代、同一仍聚焦的可编辑文本节点，且当前领域投影仍等于上一笔本地
已接受文本时，才会接住在 replacement projection 构造期间抵达的本地续写；删除、换资源/种类、禁用/只读或外部
改值仍调用 `rejectUiEvent()`。这处理连续键入的宿主时序，不是陈旧事件的通用豁免。

### 普通多行文本范围定位（macOS）

`CjguiComposableUiWindow` 类型声明为 `supported`，下述范围定位成员为 `experimental`。

`CjguiComposableUiWindow.locateAcceptedMultilineRange(nodeId, resourceId, sceneVersion, value, startByte, endByte)`
为普通可编辑多行节点定位 UTF-8 字节半开区间。应用在 owner turn 核对文档实例和正文版本，
传入 `inputSceneVersion()` 与该版本的完整正文；收到 `installed` 后再向自己的 owner 发布选区。
该结果表示真实输入代理已取得焦点和选区。定位会揭示范围起点，后续键入进入原有编辑链。
正文与内容版本在定位时保持原样，窗口交互选区按 UTF-16 单元读回。

应用切换文档时先等目标投影接受。可在正常宿主 pump 后用 `hasPendingSceneRefresh()` 观察未结算的刷新，
再核对目标和正文。忙碌、组合输入或过期场景会拒绝定位，选区边界必须落在完整字符簇之间。
已有 owned text session 沿用其票据接口。参见[共享文档窗口](examples/shared_document_window_app/README.md#定位多行文本范围)。

### 只读文本溢出（macOS）

`CjguiComposableUiStyle(textMaxLines: 1, textOverflow: "ellipsis")` 声明单行尾部省略；
`textMaxLines: 2` 等正数限制最大行数，`textOverflow: "ellipsis"` 仅在末行显示省略号。
`textOverflow: "clip"` 保留行数限制但不显示省略号。默认 `0/clip` 沿用已有换行；
`0/ellipsis` 表示单行。行数规范到 0–1024，未知手写 overflow 值规范到 clip。

声明作用于只读 TEXT 及 BUTTON 标签，使用已有测量、TextKit 字形排版和自绘；中文、组合 emoji
由系统字形／组合字符边界处理。`node.value`、完整业务字段、semantic label 和 AX 文字不截断。
可编辑输入不消费该声明。行数进入共同布局及缓存身份，变化后不能复用旧的排版／纹理。
macOS 的自动高度只读 TEXT 按系统实际排出的限行片段计高，包括 fallback 字体高于基础行高的情况。
固定高度与滚动容器的裁剪仍按原布局约束执行。
生成界面的 label/action 用 `CjguiGeneratedUiPresentation.readonlyTextStyleProperties()` 注册同名
`textMaxLines`（INTEGER）与 `textOverflow`（clip|ellipsis STRING），映射到相同样式字段；非法生成值
具名拒绝。命名样式、交互 paint 和 translation 组合保留声明。当前实际绘制消费仅 macOS；
Linux/Windows 原生绘制尚未接入，OHOS 冻结副本也未移植，本轮不宣称其他平台支持。

### 标准草稿表单的混合接入（macOS）

可直接创建包含手写区、可选运行时区、业务 owner 和独立客户端的应用：

```sh
zsh scripts/create_macos_application.sh mixed-form "/你的目录/My Print Tool"
cd "/你的目录/My Print Tool"
./run.sh                 # 先选择 Cangjie 1.1.3；默认只做本地编辑
```

窗口点击“开启本地协作”后才发布连接；`client.py` 复用公开 typed client，发现字段、
生成/重排实际结构、读写原草稿及调用 Apply。[一页接入说明](templates/macos_application/mixed_form/README.md)
列出字段/规则/布局的修改入口及示例的实验性边界。

`CjguiGeneratedUiFormBinding(domain, ownerResourceId)` 将现有
`CjguiSharedEditableFormDomain` 接到 `CjguiGeneratedUiWindowRegion`：字段规格由
`formBinding()` 派生，内容从 `formSnapshot()` 读取，编辑、Apply、取消仍进入原领域。
应用提供同一套字段定义、真实业务校验和手写布局，选择允许生成的组件；框架复用字段类型分派、
范围输入、候选提交/回滚和公开查询。新增普通字段不需要按字段名修改框架或 native。

```cangjie
let form = CjguiGeneratedUiFormBinding(domain, ownerId)
let _ = catalog.registerFields(form.fieldSpecs())
let region = CjguiGeneratedUiWindowRegion(catalog, form, "my-form")
region.attachWindow(window)
// buildUi adds region.buildNode(); the existing SceneRefreshParticipant
// delegates begin/prepare/commit/rollback/dispose to region.
// Route region.handleEvent(event), then form.handleFormEvent(event, window)
// for handwritten editors declared with the SAME field/operation identities.
let _ = connection.enableGeneratedUiProvider(region)
```

手写控件的 `resourceId` 使用字段规格，`operationResourceId` 使用业务 owner；字段标签、writer
和范围均取同一声明。生成 TEXT 使用已有范围会话，当前焦点/选择从真实窗口读回，适配器不保存
第二份草稿或选择历史。owner 与公开连接须沿既有宿主循环串行调用。只支持既定 TEXT/INTEGER/BOOLEAN
及标准 Apply/取消语义；旧字段版本无法无歧义映射时返回 None，不猜坐标。

TEXT 范围会话须配合宿主 `CjguiMacosApplicationWindowConfiguration(...,
rangeTextEditDeltaDelivery: true)`，由原范围会话消费编辑；整值预览不会再触发一次 owner 写入。

正常消费见 [通知窗口接线](examples/notification_threshold_window_app/src/notification_generated.cj)，
外部调用直接复用 [typed client 示例](examples/notification_threshold_window_app/mixed_form_client.py)：

```sh
python3 mixed_form_client.py DESCRIPTOR inspect
python3 mixed_form_client.py DESCRIPTOR create
# 在窗口编辑后：
python3 mixed_form_client.py DESCRIPTOR read
python3 mixed_form_client.py DESCRIPTOR reorder
python3 mixed_form_client.py DESCRIPTOR reject
```

示例提交真实节点数据并转换当前已接受的树，不重启或选择预写页面。它是普通公开客户端消费，
不是模型生成证明。本轮仅验 macOS；同 key/同绑定重排与续写通过，跨绑定换写和其他平台未扩验。
通知混合窗口的主体闭环按已验版本保留；macOS 普通单行模态返回随同一候选在原生主线程
安装目标和精确选区，仓颉仅消费实际回执。最终候选 Esc 后直接 Z、Y 的草稿读回为 ZY。
安装拒绝保留原返回位置供明确重开，仍需新请求真实安装；候选拒绝/取消有明确终态，
换绑不得复用原位置。文本聚焦不能代替选区安装。具体版本与原件见
[E 当前结果](../../artifacts/e-astra-mechanisms-20261005/caret-regression/searchable-panel-current/RESULT.md)。

### 可搜索选择面板（macOS）

`CjguiSearchableSelectionPanel` 组合普通输入、虚拟列表、弹层和主题。应用提供稳定 `key`、
`title`、`detail`、`shortcut`、`keywords`、可用性与原因；框架处理查询、鼠标确认、上下键、
Enter、Esc、空结果、禁用项和焦点恢复。默认按名称/说明/关键词做 ASCII 不区分大小写的子串匹配，
其他文字精确匹配；`open(..., matches: ...)` 可提供应用自己的元数据过滤函数。不会读取条目对应的内容。

```cangjie
let picker = CjguiSearchableSelectionPanel("delivery-channel")
picker.open("选择通道", ArrayList<CjguiSearchableSelectionItem>([
    CjguiSearchableSelectionItem("email", "邮件", keywords: "mail"),
    CjguiSearchableSelectionItem("sms", "短信", isEnabled: false, disabledReason: "尚未配置")
]), window.editingFocusReference() ?? window.focusedNodeReference() ??
    CjguiComposableUiNodeReference.manual(36)) // 36 是打开面板的现存按钮
// buildUi: return picker.attachTo(base, theme)
// uiSceneVersion: include picker.revision()
// SceneRefreshParticipant.candidateSceneCommands: include picker.commands()
// applyUiEvent: if (let Some(result) <- picker.applyUiEvent(event)) { return result }
// After the normal host.pumpOneTurn():
if (let Some(item) <- picker.takeConfirmed(window)) {
    applicationChooseChannel(item.key)
}
let failure = picker.takeConfirmationFailure()
if (failure.size > 0) { applicationShowStatus(failure) }
```

每次打开固定一份条目快照，过滤只改变结果映射，已物化行以本次打开生命周期和原条目身份保持稳定。
列表只构建可见行。取消使用已有弹层 anchor 恢复编辑目标与选择；确认动作须在正常宿主轮之后通过
`takeConfirmed` 取出，且只取一次——它等关闭场景及原焦点恢复完成后才返回，打开新文档不会再被旧弹层抢焦点。
`takeConfirmed` 观察原恢复事务的 installed 结果；普通字段原生恢复失败不会再冒充成功，
也不会在同一关闭轮通过 fallback 重试吞掉错误。终态失败丢弃本次确认，应用在每轮调用
`takeConfirmationFailure()` 显示原因，允许重新打开；pending 沿用现有恢复，已有 need_prepare_installation
结果转为本次面板失败，不另建恢复队列。取消也报告恢复失败。已聚焦的非文本触发器只有无需恢复选区时
才返回 focused。`window.modalReturnPositionState(target)` 是只读实验性观察，不授权输入。
`editingFocusReference()` 复用 owner 编辑位置或普通输入的既有有效书签；首次没有文本位置时，
调用方将现存触发按钮作为 anchor，不要求恢复一个从未建立过的文本选区。
组字中的 Enter/Esc 留给系统文本服务。普通应用复用见
[通知阈值的通道选择](examples/notification_threshold_window_app/src/main.cj)。Pharos 的文件目录和命令执行仍属于产品。

### 重复组件实例与命令生命周期

`CjguiComposableUiComponentRegistry` 是每个 controller 持有的有界（64 个 live
实例）仓颉构建上下文。列表重排不能用数组下标当 key；实例提供 `nodeId(localKey)`、
`semanticId(localKey)` 和 `focusScopeId()`，所以一个字段组/编辑器函数不必再预留全局数字段。
同一候选轮重复 `use(key)` 返回 `duplicate_component_key`；临时隐藏请调用 `retain(key)`，恢复时
保留原实例身份。注册表没有进程级实例表；每个实例最多 64 个局部 key，超限显式失败。

动态组件 controller 应同时实现 `CjguiComposableUiSceneRefreshParticipant`：其
`beginSceneRefresh()`、`prepareSceneRefresh()`、`candidateSceneCommands()`、`commitSceneRefresh()` 和
`rollbackSceneRefresh()`直接委托给 registry。窗口在一次 refresh 中依次构造候选组件/scene/command，
校验并交给 native staging；只有 native present 被接受后才同步提交组件身份与命令。测量、布局、逐节点
setter、present 或命令校验失败都会丢弃候选，继续保留旧 scene、旧命令和旧 live 实例；相同重试不会反复
生成候选身份。旧 `begin()`/`finish()` 仍保留给低层兼容调用，但普通应用不应在 `buildUi()` 中提前销毁实例。

组件的公开窗口投影 `semanticId` 是 generation/slot 组成的 opaque 安全令牌（例如
`component-12-2`），不是业务 key 的可解析编码；业务 key 仅由 controller 内的 registry
持有。这样公共空白分隔协议保持严格，不会让任意 local key、分隔符或换行进入 transport。

`cjguiComposableVertical(..., inputScopeId: instance.focusScopeId())` 可把一个组件根设为普通
焦点范围，不会创建 native layer。上述 participant 路径会自动替换已接受 scene 的完整命令集合，应用
不应在每个 `pumpOneTurn()` 后无条件调用 `replaceCommands()`；低层 `replaceCommands(commands)` 仍只接收
当前已提交 scene 中有效 target 的完整新集合，失败保留原集合；`revokeCommand(id)` 用于独立撤销。相同 Command
快捷键可用于不同 scope，但同一 scope 的冲突会失败。键盘先取当前 focus scope 的声明；没有
scope 时才可取 global fallback，因此顶层 layer/另一个编辑器不能穿透到 base command。Cmd-A/C/X/V
和 marked text 仍由原生文本服务优先；无快捷键菜单动作应走自己的 Cangjie 菜单/动作调用，不要填造
一个快捷键。另有 `up/down/enter/escape` 四种无修饰键，声明 `usesCommand: false` 时必须指定非空
`focusScopeId`；普通字符不能声明成无修饰快捷键。注册表与刷新参与者的类型声明为
`supported`，未登记的成员接口为 `experimental`。native 可短暂保存已接受的稳定
command id 以回投 FIFO，业务语义、callback 和 action name 由仓颉端持有。

### 可组合矢量图形

`src/composable_vector_graphics.cj` 提供不携带 Metal/AppKit 对象的纯值描述：
`CjguiComposableUiVectorPoint(x, y)`、`CjguiComposableUiVectorColor(red, green, blue, alpha)`、
`CjguiComposableUiVectorPaint(fill, stroke, strokeWidth, cap, join)` 和
`CjguiComposableUiVectorGeometry`。几何工厂为：

```cangjie
let geometry = CjguiComposableUiVectorGeometry.ellipse(
    160.0, 110.0, CjguiComposableUiVectorPoint(80.0, 55.0), 42.0, 30.0, paint)
if (let Some(value) <- geometry) {
    root.add(cjguiComposableVectorGraphic(22, "status-graphic", value,
        CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 220)))
}
```

`line`、`polyline`、`ellipse` 和 `simplePolygon` 均返回 `?CjguiComposableUiVectorGeometry`；
工厂返回 `None` 时，调用者必须保留旧场景或显示明确失败，不能截断点数组或用矩形替代。
点和椭圆边界使用 geometry 的 `viewBoxWidth/viewBoxHeight` 逻辑坐标，组件 layout bounds 负责缩放；
命中也在同一几何坐标中进行，而不是把整个节点外接矩形当作命中区域。`cjguiComposableVectorGraphic`
的 `interactive` 默认为 `false`，只有声明 action 后才进入既有 composable 事件/授权 owner。

本阶段限制为最多 12 个点：line/polyline 需要 2–12 个点，simple polygon 需要 3–12 个点；
凹的简单闭合多边形受支持，洞和自交被拒绝。所有点和椭圆边界必须落在正的有限 viewBox 内，
相邻重复点、零长度、零面积、非有限值、容量超限和不可见画笔都会显式失败。颜色 RGBA 必须在
`0..1`；fill/stroke 至少一个 alpha 大于零；透明 stroke 可使用宽度 0，非透明 stroke 必须宽度大于零。
端点 `BUTT/ROUND/SQUARE` 与连接 `MITER/BEVEL/ROUND` 仅描述描边，不改变填充几何。
`cjguiComposableVectorGraphic`、`CjguiComposableUiVectorGeometry.polyline`、
`CjguiComposableUiVectorGeometry.simplePolygon` 等 16 项已登记声明为 `supported`；
F6 包外自动窗口已记录折线、填充/描边多边形和
缩放命中的实窗断言，正式关单签署由包外验证账本登记。可运行的
`polyline`/`simplePolygon` 用法见
[adaptive_layout_public_consumer 样例](examples/adaptive_layout_public_consumer/README.md)
（导出包内为 `consumers/adaptive_layout_public_consumer/README.md`）。
`CjguiComposableUiVectorGeometry.line` 和
`CjguiComposableUiVectorGeometry.ellipse` 未登记，为 `experimental`。
耳切、GPU 合批、布局缩放和几何命中由框架主链负责。

两个 public-only 消费场景位于 [framework_preview_vector_consumer.cj](probe/framework_preview_vector_consumer.cj)：
纯 UI 图表组合 line、polyline 和带填充/描边的简单多边形；共同操作窗口把已有
`CjguiSharedOperationList` 的 `isMarked` 作为 durable owner，通过 `SET_MARKED` 外部授权写入投影颜色，
再由同一 controller 的人侧 action 切回并读回状态。消费者只读取 controller/window projection 的字段，
不读取 native/test seam。验证入口为 `native/scripts/verify_composable_vector_graphics_consumers.sh`。

### 应用命令、菜单与快捷键

窗口消费者可以用公开的 `CjguiComposableUiCommand` 把一个稳定命令声明为现有按钮的语义入口：

```cangjie
let scope = CjguiComposableUiIdentityScope("editor")
let command = CjguiComposableUiCommand(
    "editor.publish",
    CjguiComposableUiNodeReference.scoped(scope, "publish"),
    "发布",
    CjguiComposableUiShortcut("p"),
    "Editor", 0, isEnabled, isChecked
)
```

命令由实现 `CjguiComposableUiSceneRefreshParticipant` 的 Cangjie owner 在每次候选 scene 中返回；`scope.local("publish")` 是稳定目标，不能用列表下标或 native 对象替代。`CjguiComposableUiShortcut` 的快捷键是可选的：带快捷键的声明进入平台菜单投影，不带快捷键的声明仍可被仓颉拥有的自绘菜单通过 `window.invokeCommand("editor.publish")` 调用。`focusScopeId` 可将同一个命令 vocabulary 限定到当前焦点范围；相同 scope 的重复命令或快捷键冲突会使候选失败。

`isEnabled` 和 `isChecked` 是当前已接受 Cangjie 声明的投影。disabled 命令、目标已移除、目标换绑、候选 scene 未被 native 接受，都会 fail closed：调用返回 `false`，保留上一份 accepted scene/命令集合，不静默重定向到另一个按钮。命令处理仍进入 owner 的 `applyUiEvent()`；按钮、平台菜单和自绘菜单因此共享同一动作与领域状态。结果可用 `window.windowProjection().fieldValues` 读回，但这只是 owner 状态的只读投影，不是第二个真相源。

`isCheckable`（命名参数，默认 false）把声明区分为可勾选命令与普通动作：未勾选的可勾选命令（`checked=false, isCheckable=true`）和普通动作（两者皆 false）是两个事实，任何语义读者都不得从标签中的 ✓ 或 checked 值反推可勾选性。声明为可勾选后，工具栏、命令面板、自绘菜单行的按钮以 macOS 标准语义暴露：AX 角色为 AXCheckBox，AXValue 为声明 checked（VoiceOver 读作 checked/unchecked），metadata 的 `disabledReason` 作为 AXHelp 说明；普通动作保持 AXButton。同实例更新保持 AX 引用有效，checked/enabled/help 的已接受实际变化以 AXValueChanged 通知派生，静置不重复通知、不抢焦；移除或换绑使命名旧身份的引用失效。原生菜单继续消费同源声明设置菜单项勾选状态。

命令诊断有发布身份：`window.commandPublicationRevision()` 是已接受命令集合的单调修订号，`replaceCommands`/`revokeCommand`/候选接受与撤销都在同一漏斗更新它；投影未变化（同集合同序同值）不升版，失败候选保留旧发布。`diagnosticCommandSnapshot` 快照记录该修订号并支持 `startIndex`/`expectedPublicationRevision` 有界翻页（窗口单次读取钳制 256 条，Inspector 每页 64 条，`nextIndex` 指向下一页），期望修订不匹配返回 `stale_publication`；窗口身份和 scene 版本因此不再是判断命令快照新鲜的充分条件——Inspector 命令视图同时比较两者并提供首页/下一页，未读取部分以总数与截断标记呈现。诊断保持只读：不执行命令、不试探测可用性。

工具栏与面板消费同一份 `CjguiCommandToolbarPlacement`。owner 在每次候选 scene 重建命令和元数据列表，并用 `cjguiCommandToolbarPlacement` 重新投影；运行时增删命令、全部清空和恢复都是合法集合。空集合组装为空工具栏；面板已打开时用 `CjguiCommandPalette.updateItems` 更新，空态仍可取消，查询与仍然有效的高亮保留，相同投影不升版本。`searchCommandId` 命中的声明投影为搜索钮：其 `isEnabled` 直接决定按钮 enabled，声明被移除时搜索钮一起移除。搜索钮始终使用 metadata 中的 owner action，不能包成 `CJGUICOMMAND:`，否则 `invokeCommand` 会重新进入同一按钮；普通命令触发钮才使用该前缀交给消费方转 `window.invokeCommand`。设置应用的双作用域实例提供了可运行的消费样例：`settingsScopedCommands`／`scopedPlacementFor`。

单层右键菜单由 `CjguiContextCommandMenu` 从同一命令集合派生，不需要应用维护第二张动作表或硬编码菜单槽位：

```cangjie
class Editor <: CjguiComposableUiContextMenuRequestHandler {
    let window: CjguiComposableUiWindow
    let commands: ArrayList<CjguiComposableUiCommand>
    let metadata: ArrayList<CjguiCommandToolbarMetadata>
    let menu = CjguiContextCommandMenu(scope, "editor-context-menu")

    public func requestContextMenu(request: CjguiComposableUiContextMenuRequest): Bool {
        return menu.open(window, request, commands, metadata, "editor-card",
            searchCommandId: "editor.search")
    }
    public func contextMenuRequestEnded(requestId: Int64, reason: String): Unit {
        if (menu.requestEnded(requestId)) { window.requestRefresh() }
    }
    // 命令集变化时（增删/禁用/换目标）用同一来源重新投影；可执行集合变化
    // 会退役菜单，由窗口按既有生命周期结束请求。
    public func commandsChanged(): Unit {
        if (menu.isOpen()) {
            let _ = menu.reconcile(window, commands, metadata, searchCommandId: "editor.search")
        }
    }
}
```

`cjguiContextCommandMenuProjection` 复用工具栏的标题、快捷键提示、checked、enabled 与 metadata 禁用原因，并按 `searchCommandId` 排除搜索命令。enabled 声明保留命令自身的 `targetReference`；窗口在 declare 时按 accepted scene 解析它，并与请求的 node/resource/kind/identity/value 逐项比较，因此 A 目标请求拿到 B 命令会直接被拒绝，而不是在投影阶段改写目标后通过。disabled 行仍可见但不 declare。`CjguiContextCommandMenu.reconcile` 只允许标签、checked 和禁用原因在原集合内更新；enabled 集合、目标引用或焦点范围变化时菜单退役，旧行不再挂载。`declareContextMenuCommand` 用 `source` 显式区分两种来源：默认 `CjguiContextMenuCommandSource.RequestLocal` 保持原 API 契约，命令只需属于当前右键请求，不要求另外注册为窗口普通命令；`CjguiContextMenuCommandSource.WindowCommand` 引用窗口已声明的命令，声明和执行都重新读取当前 `commandBindings`，要求命令仍存在、启用且 target 引用、焦点范围、完成策略未变，invoke 用当前声明重新解析目标。窗口来源在 lookup 失败时只拒绝（`command_revoked`），不会降级为请求局部命令；两种来源共用同一个 request、accepted target、选择票据校验与 `invokeContextMenuCommand` 执行路径。因此旧行、旧 requestId/commandId 调用或应用已撤销的窗口命令都只会被拒绝，零业务写入；请求局部命令（如 range_text_window_app 的 select_all）保持原行为。`CjguiContextCommandMenu.open` 默认按 `WindowCommand` 声明调用方命令集；菜单行只属于当前请求时显式传 `source: CjguiContextMenuCommandSource.RequestLocal`，不会跳过 accepted target 校验。菜单按钮的 action 是 `CJGUICONTEXTCOMMAND:<requestId>:<commandId>`，消费方必须把它交给 `window.invokeContextMenuCommand(requestId, commandId)`，不能走普通 `invokeCommand`，也不能把旧请求重绑到新目标。键盘操作复用窗口已有的层内焦点遍历：菜单按钮的 inputScope 让 ↑↓ 只在本层可聚焦按钮间移动并跳过禁用行，聚焦行由 `interactionStyle.focused` 背景/边框绘制，不改变 checked 或原正文选区；Enter 激活当前行后仍经同一 `invokeContextMenuCommand` 恰好执行一次，失效／撤销／禁用声明按来源规则拒绝；Esc 走既有的 `escape:<requestId>` 取消和层移除焦点返回，不新增菜单生命周期或动作表。`CjguiContextCommandMenuStyle.maxHeight` 大于 0 且内容更高时，菜单层固定为 `maxHeight`，行仍全部保留在声明中，只由一个 `CjguiComposableUiScrollViewport` 绑定的滚动区裁剪；滚轮、导航聚焦后的 `revealAcceptedNodeIfNeeded` 和 accepted scene 的偏移都使用这同一滚动状态，不另建偏移模型。菜单同时通过 `initialFocusReference` 指向首个启用行（或启用的关闭行），让初始焦点落在真实行而不是覆盖层的滚动区，保证 Tab/Down 进入本层。长标签和禁用原因用公共 `textMaxLines: 1` + `textOverflow: "ellipsis"` 绘制，节点的 label/value 仍保留完整原文，AX 语义不截断。全部行禁用时菜单在首行提供启用的“关闭菜单”入口（action `CJGUICONTEXTMENUCLOSE:<requestId>`），初始焦点落在它上面；Enter 只调用菜单已有的 hide + requestRefresh，经窗口既有 layer 结束/焦点返回路径以 `dismissed` 收尾，不执行任何业务命令，旧 id 的 close action 被拒绝；Esc 与 outside 仍走原取消路径。设置应用用 `CJGUI_SETTINGS_NARROW=1` 启动 460×760 窗口和 `maxHeight: 132` 菜单跑窄窗链；生成的表单字段写回继续要求宿主配置 `rangeTextEditDeltaDelivery: true`（既有通道，不是菜单新增状态机），否则生成的整值 `TEXT_CHANGED` 会被会话回显跳过而 owner 收不到逐键增量。

native 只保存当前 accepted scene 的菜单标题、分组、可选快捷键和 enabled/checked 投影，并在输入到达时回到 Cangjie target；它不解释业务 `command id`，不保存 callback/action name，也不拥有资源、权限或版本。菜单和快捷键仅在 macOS bridge 的平台边界内成立；Cmd-A/C/X/V、marked text 和输入法继续由系统文本服务优先处理。其他平台或没有平台菜单的宿主应使用同一个 Cangjie command declaration 和自绘 surface，不能假定 AppKit 菜单存在。

macOS 的标准 **Quit** 仍由 Application 菜单的 `terminate:` 发起，但 bridge 只将其合并为一个退出意图；正常应用回合调用既有的 `CjguiMacosApplicationExitDecisionProvider`，再由已有 `requestApplicationExit()` 统一关闭窗口、外部连接和主循环。native 不保存或执行保存/退出业务决策，也不会在主线程同步等待 Cangjie。拒绝退出会保留应用可继续编辑；同一轮重复 Quit 只产生一个待处理意图。

当当前 Cangjie owner 声明 `command+z` 或 `shift+command+z`，其命令优先于标准 Edit responder：平台仍保留 Undo/Redo 条目，但会移除该条目的 key equivalent，使实际键盘事件只进入当前 owner。顶层 layer 或 disabled owner 的同一声明同样保留该快捷键，避免静默回退为文本 undo/redo；只有没有任何已声明 owner 的快捷键才由标准文本 responder 处理。该规则不创建第二套 undo 栈，也不改变 Cmd-A/C/X/V、剪贴板或系统组合输入。

平台菜单更新比较的是有效投影，而不是任意 scene 版本：当前 accepted 命令集合、enabled/checked、有效 `focusScopeId` 和当前 key-window 身份都没有变化时，普通 scene 内容（例如说明文字或布局版本）的刷新不会重新创建 `NSApp.mainMenu`。切换 key window、焦点范围或命令菜单投影本身变化时才更新平台菜单；这不改变 Cangjie owner 对按钮、菜单和 `window.invokeCommand(...)` 的单一动作归属。

`CjguiComposableUiCommand`、`CjguiComposableUiShortcut`、`CjguiContextCommandMenu`
等已登记声明为 `supported`。`CjguiCommandToolbarPlacement` 和
`cjguiCommandToolbarPlacement` 为 `experimental`，清单外的公共符号也默认
`experimental`。导出预览可用下列命令验收公共消费。

```text
source /Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3/envsetup.sh
CJGUI_PREVIEW_CONSUMPTION_KEEP_TMPDIR=1 \
  zsh runtime/cjgui/native/scripts/verify_framework_preview_consumption.sh
```

该检查会把 [framework_preview_command_menu_consumer.cj](probe/framework_preview_command_menu_consumer.cj) 复制到含空格的导出目录，构建并运行两个不同 owner 的命令窗口，验证稳定 target、按钮/菜单同一 action、projection readback 与 disabled 拒绝。成功行包含 `command_menu=build_and_run`、`command_owners=2`、`command_projection_readback=true`，并给出 `command_manifest`、`command-menu-preview-run.log`、source/bundle SHA-256 和 `evidence_tmp_root`；设置 `CJGUI_PREVIEW_CONSUMPTION_KEEP_TMPDIR=1` 才保留这些临时证据。

同一检查还会把 [framework_preview_vector_consumer.cj](probe/framework_preview_vector_consumer.cj) 复制到导出框架，迁移到含空格路径后构建并运行图表消费者和共同操作消费者。成功行包含 `vector=build_and_run`、`vector_chart_consumer=true`、`vector_external_color_write=true`、`vector_window_projection_readback=true` 和 `vector_human_action_after_external=not_run`，并给出 `vector_manifest`、source/bundle SHA-256 与 `evidence_tmp_root`；它故意不在生产消费者内注入输入。若要验证桌面输入接续，应运行 `--run-vector` 并把真实窗口操作、公开连接读写和窗口投影逐项记录为独立证据。这项检查证明的是导出源码、正常宿主、授权外部修改和窗口字段读回，不等同于桌面输入、完整 GPU completed、安装、公证或发布。

多行文字仍由 AppKit TextKit 负责组合、选择与字形排版，仓颉 document owner 只接收已提交
投影。它的公共 UTF-8 边界当前是保守 profile：拒绝 UTF-8 标量内部、CRLF、常见组合标记/变体
选择器/肤色/ZWJ 相邻位置，并按连续区域指示符成对处理；这不是“已实现全部 Unicode extended
grapheme segmentation”的承诺。原生 TextKit 的位置与公共 UTF-8 转换分别验证；消费者不得把被
拒绝的公开范围静默取整到另一段文字。

可参考两个布局不同、但共享同一渲染/输入主线的正常入口：

- [adaptive_layout_public_consumer](examples/adaptive_layout_public_consumer/README.md)：
  并列的两个可组合组件以稳定业务 key 声明普通 scope，并可在运行时隐藏、恢复和
  替换同 chord 的 scoped command；`zsh run.sh --build-only` 只重建/签名，
  `zsh run.sh` 启动窗口。它的可授权 `SET_MARKED` 外部写入会由同一 controller 的
  下一轮投影读回，不把外部连接另作内容 owner。
- `examples/rule_set_window_app/`：命令行、可滚动规则列表、详情草稿和文件动作；
  `zsh run.sh --build-only` 只重建/签名，`zsh run.sh` 启动窗口。
- `examples/notification_threshold_window_app/`：卡片式通知通道/阈值/开关配置；
  当前草稿、草稿版本与已应用基线都由 `notification_threshold_application/` 所有，
  外部可读取/编辑草稿，旧基线应用会返回 `stale_draft`，而
  `notification_threshold_consumer/` 仍可在不启动 renderer 的情况下使用同一领域。

上述入口中，列入首版候选 `supported` 清单的部分按 `additive_only` 源码兼容规则
执行；未列入清单的入口仍为 `experimental`，没有兼容承诺。包版本仍为 `0.0.0`，
当前是首版候选而非稳定控件库，不宣布稳定版本或 ABI，也不承诺完整 IME、富文本或
多平台行为。一次 `layout` 只在本次递归求解内复用相同的文本、完整 style 和约束宽度
请求，容量上限 1,024，调用结束即丢弃；它不保存第二份组件树，也没有开发者维护的脏标记。
`layoutWithMetrics(..., reuseMeasurements: false)` 是用于测试差分的实验性无复用参考入口，
返回同一 canonical scene 与本次只读测量/递归工作计数，不能作为第二个运行时状态 owner。
生产窗口通过 `CjguiInternalRendererTextMeasurer` 调用与绘制相同的 AppKit 字体服务，按字号、
字重、字体族和约束宽度得到字形 bounds、行高和基线；其跨刷新 scalar 缓存键包含这些实际影响项，
容量限制为 128。生产测量失败会令本轮投影失败、保留旧场景并给出
非 OK 状态，不能静默当作真实测量成功。

预览版 `CjguiComposableUiMultilineNaturalHeightMeasurer` 是多行输入框的可选高度查询：布局在解析出
最终内容宽度后，用与绘制/输入一致的 TextKit word-wrap 和零行片段 padding 求全文自然高度；
未实现该接口的自定义 measurer 仍走原 `measure(...).height`。两种查询按角色分别缓存，原四指标
`measure` 的 char-wrap 语义不变。该高度查询需要完成全文布局，不承诺任意规模文本的恒定耗时。

单行静态文字、按钮及文本/整数/布尔字段的可见文本由
TextKit/AppKit 完成 shaping 后，在场景提交前栅格成节点持有的 Metal 纹理；形状、图片和这些
文字纹理严格按同一已接受 scene 的 painter order 合成。活动单行字段把唯一 `inputProxy` 的文本、
选区、光标和 marked range 作为派生纹理状态；TextKit 仍是 IME、候选和选择的唯一 owner。多行字段
同样复用该唯一 TextKit layout graph 的可见 glyph、选择、光标和候选几何，但将其离屏结果作为有序
scene 纹理提交，不再有置顶的正文覆盖层；因此这不是自研文字引擎或第二份可写正文。文字纹理没有
跨场景的全局缓存：它随已接受/COW 场景的节点（最多 1,024 个）存活，key 包含实际文本、字体、原始
几何、resolved 可见 tile、tile 相对 node 的偏移、scale、选区和组合状态。tile 保留原布局宽度而只栅格
node∩clip；单节点最多 8 MiB、已接受 scene 合计最多 24 MiB，资源失败保留旧场景/旧派生纹理并按声明的
重试边界处理；
完全裁掉、替换或关闭时释放。首次帧的 GPU readback 是诊断，不会因每次正常编辑而同步执行，也没有
另建领域状态或透明原生控件覆盖页面。

`CjguiComposableUiStyle` 提供字号、字重、`system`/`monospaced` 字体族、最小/期望/最大
尺寸与横纵对齐，以及独立的 `cornerRadius` 与 `clipsContent`；前者只修饰本节点的边框/背景，后者才将
圆角传为子内容、Metal、TextKit、命中和滚动共用的 resolved clip。row/column 先保留 fixed/min 约束，增长子项触及 max 后把剩余空间继续交给
仍可增长的同级项，整数余量按声明顺序稳定分配。横向子项的自然高度使用它已分配的宽度测量，
而不是把行高当作文字宽度。空间仍不足时只按既有父 clip 裁剪，不悄悄破坏 fixed/min。
未知字体族归一为 `system`。`CjguiComposableUiTheme.beaconDark()` 和
`paperLight()` 提供两个可复用主题，局部样式仍可覆盖。`cjguiComposableImage` 用逻辑资源
ID、版本、路径和缩放模式声明 PNG；native session 私有地以三者为键用 `MTKTextureLoader`
解码 Metal 纹理，只保留活跃资源，并将可复用缓存限制为 8 项、32 MiB。资源缺失或无效会拒绝该次场景投影；
同 ID 的版本/路径更新、移除和关闭都会走受控失效与回收。样例 `run.sh --build-only` 会把
蓝色 `composable-beacon.png` 与珊瑚 `composable-beacon-coral.png` 放入 bundle 的
`Contents/Resources`；正常 bundle 消费者应传入文件名等 bundle-relative 路径，不应把
源码树前缀传给运行时资源解析。

节点可显式声明 `displayValueRole`（例如 `draft`、`applied`）；外部投影同时输出直接可解析的
`WINDOW_FIELD_VALUE node resource field role value_source typed_value`，不要求消费者拆解关系
目标 ID。普通循环应在真实外部 `INVOKE` 后调用 `requestRefresh()`，随后调用
`refreshIfNeeded()`；后者只比较 Cangjie UI revision 与 native resize revision，空闲和
`GET_CONTEXT`/`GET_CHANGES` 不会执行 `buildUi`、布局或 native 重交。兼容的 `refresh()`
仍是一次显式保守重建。相同候选场景不配置或提交 native 场景，测量命中缓存时也不重复跨 FFI；
仅层级/绑定变化会刷新仓颉语义投影而不强制 GPU 提交。多行 TextKit 缓存按稳定节点/资源身份、
实际文本、字体/颜色和宽度失效，不会因整幅 projectionVersion 变化而作废。通用的透明图片首帧诊断若
无法安全比对源像素会标记 `image_pixel_unverified`，不冒充绘制失败或像素相等；原生场景探针
已以测试侧生成、非方形的已知 RGBA fixture 对生产 drawable 逐像素验证 FIT/FILL、裁剪、
完全透明和半透明合成，并有省略图片节点的负对照。节点还能声明 `enabled`，文本/整数字段
可声明 `readOnly`：禁用节点不再获得焦点或事件；只读文本仍允许聚焦、选择和复制，但不能进入
编辑领域事件。物理中文 IME 的候选、提交、删除和粘贴尚未实测，不能由程序化 Unicode
输入替代。`WINDOW_*` 诊断把 session、当前/accepted/submitted scene、Metal readback
completion、多行 TextKit tile prepare、pending/failure 和 build/layout/submission 计数分开；
`WINDOW_WORK_TIMING_MS` 是最近一次真实 projection 的 build、layout、实际 native
text measurement、native staging/present 四项单调时钟诊断，`WINDOW_MEASUREMENT_CALL_COUNT`
是该轮越过 production measurer cache 的调用数。`0` 表示小于当前毫秒分辨率或该阶段未发生，
不能解释为端到端延迟为零；它们不是业务延迟、GPU 完成或人眼可见证明。Metal completion 与 overlay
绘制都不等于用户肉眼看见，故 `presentationState` 仍为
`unavailable`。临时测量或 drawable/encoder 不可用会保留上一有效场景和输入映射，标记
`refresh_*` pending，等待一次显式 `retryPendingRefresh()`、真实外部变更、resize 或人机事件；
不会在空闲循环无限重试。

## 开发者诊断（macOS）

`CjguiMacosInspector` 类型声明为 `supported`，下述诊断叠加与读数入口为 `experimental`。

普通应用的主题、导航、资料行、操作和反馈可先用 [桌面样式角色](STYLE_ROLES.md)，
布局组合见 [工作区配方](LAYOUT_PRIMITIVES.md)。`boundStyle()` 整组安装基础样式与交互态；
`alignX/alignY` 仍是节点在父容器中的位置。

普通窗口可调用 `window.diagnosticSnapshot(maximumNodes: 128)` 读取有界只读值，
用 `window.setDiagnosticOverlay(CjguiComposableUiDiagnosticOverlayOptions(true,
selectedIdentityKey: "semantic:..."))` 显示布局、祖先裁剪、效果输出与实际背景采样框；
传入 `CjguiComposableUiDiagnosticOverlayOptions(false)` 关闭。叠加层默认隐藏，
位于原生业务画面和文字之上，不建立业务节点或 AX 元素，不参与命中、焦点与背景采样。

需要定位零尺寸或屏幕外节点时，传 `includeNonVisible: true`（Inspector 已采用），
仍按 accepted version 有界分页。节点的 `layout` 给出原声明 fixed/min/ideal/max、
grow/位置对齐、父内容区、矩形溢出/裁剪，以及 selected/checked/focused/hover/pressed/disabled。
`labelAndValueEmpty` 只表示投影标签和值都空，不查询业务正文。可用 `constraintSummary()`
和 `stateSummary()` 输出短解释；读取不触发 build/layout，不复制文本。
macOS 对已提交的只读省略 TEXT 提供按节点的
`window.diagnosticTextLayout(node, snapshot.sessionIdentity, snapshot.acceptedSceneVersion)`，其中 `node` 取自该快照。
Inspector 选择文字节点时读取同一入口。内容框是左上为原点、y 向下的节点局部点坐标，
行数及 `ellipsized` 取自生产绘制的排版，祖先裁剪仍读 `clipBounds` 和 `clipConstraints`。
只有 `status == "available"` 时使用这些事实。未提交、过期、无已绘制排版或其他节点类型返回具名状态，
读取不重新排版或改变窗口。帧号指向提交，实际显示仍由窗口画面核对。
默认筛选是布局/效果输出与视口的矩形相交候选，不能当作严格可见性；圆角、变换、
兄弟遮挡和最终像素另按对应证据判断。滚动内容超出父矩形本身也不表示错误。

快照分页上限为每次 256 个可见节点，携带窗口 session 与 accepted scene version；
后续页传入 `expectedSessionIdentity`、`expectedAcceptedSceneVersion`，过期返回
`stale_accepted` 和空节点。节点只含身份、几何、有效祖先裁剪及同版本原生几何，
不复制正文值。`acceptedSceneVersion` 与 `submittedFrameIndex`、`completedFrameIndex`
分别表示声明接受、提交与异步 GPU 完成，不能混读；最近一次 build/layout/submit
时长属于刷新尝试，可能来自被拒候选。后端尚未发布的 raster/upload、效果 pass、
缓存命中及在途字节返回 `-1`，不解释为零。当前叠加层仍随整幅场景重绘，
开启或关闭诊断自身不要求 GPU 提交。

## 已有检查入口

以下命令是当前工作树的针对性复核入口；通过它们不等同于 API 稳定、打包发布或第三方模型兼容。
工具链及 SDK 以实际机器为准，遇到问题再查 [构建资料](../../docs/setup/BUILD_FROM_ZERO.md)。

在仓库根目录：

    unset SDKROOT CJ_GUI_SDKROOT
    source /Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3/envsetup.sh
    zsh runtime/cjgui/native/scripts/verify_internal_renderer_clear_window.sh
    zsh labs/macos_bridge_smoke/scripts/verify_auto_close.sh

在 runtime/cjgui 目录：

    cjpm test --parallel 1 --no-progress
    cjpm build --skip-script
    cd shared_operation_core && cjpm test --no-color
    cd ../examples/shared_operation_second_consumer && zsh test.sh
    cd ../backup_rule_config_consumer && zsh test.sh
    cd ../rule_set_application && cjpm test --no-color
    cd ../rule_set_second_consumer && zsh test.sh
    cd ../rule_set_window_app && zsh run.sh --build-only
    cd ../notification_threshold_window_app && zsh run.sh --build-only
    cd ../.. && zsh native/scripts/verify_composable_ui_layout.sh
    zsh native/scripts/verify_composable_scene_renderer.sh
    zsh native/scripts/verify_composable_ui_window_controller.sh
    zsh native/scripts/verify_composable_ui_appkit_text.sh
    zsh native/scripts/verify_composable_structural_history_once.sh

根包的普通 `cjpm test` 会先运行 `build.cj`，生成并链接内部 AppKit/Metal/MetalKit
sidecar；`cjpm build --skip-script` 只在该 archive 已存在时用于复核源码构建。此机器的
1.1.3 默认路径使用 `xcrun` 选择的 SDK；如需针对旧 1.1.0 或兼容性回退，可显式设置
`CJ_GUI_SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk`。R1 verifier 将 wrapper
与 probe 放在同一临时 package 编译；它成功不代表 API 稳定、发布完成或第三方环境兼容。
窗口样例迁移后的构建与已完成的 GUI 验收见
[shared_operation_window_app](examples/shared_operation_window_app/README.md)；纯 core 列表与备份规则消费者的
独立 AF_UNIX 验收见 [shared_operation_second_consumer](examples/shared_operation_second_consumer/README.md) 和
[backup_rule_config_consumer](examples/backup_rule_config_consumer/README.md)。

共同操作的仓颉符号按清单分级。`CjguiSharedOperationWindowProjection` 与
`CjguiSharedOperationExternalConnection` 的类型声明为 `supported`，清单外的公共符号为
`experimental`。应用开发者定义资源类型、上下文、资源字段、动作描述、typed 参数、目标集合与业务结果；领域自身拥有版本和修改真相。共享 transport 只处理私有 descriptor、分片 frame、作用域和声明校验，随后调用领域的外部入口；人类入口调用同一个领域处理器。外部 `GET_CONTEXT`、`GET_CHANGES` 与动态 `INVOKE` 使用稳定 ID 和刚读到的版本；增量游标过期时必须全量重同步。不要把固定 socket、分隔符协议、单次读取或 UI 投影当作业务真相。

## 相关入口

[项目方向](../../docs/core/GUI_PROJECT_DIRECTION.md) · [架构契约](../../docs/core/AI_NATIVE_UI_SEMANTICS.md) · [当前任务与交付状态](ACTIVE_DIRECTION.md) · [验收标准](../../docs/core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md)

[有序 GPU 合成阶段](../../docs/plans/2026-09-13-ordered-gpu-composition-milestone.md)为历史交付参考，不是当前任务。

旧长篇阶段记录见 [历史快照](../../docs/archive/2026-09-11-direction-governance/README.md)。
