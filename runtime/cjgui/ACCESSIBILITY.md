# 公共表单的可访问事实与操作

本页的 `semanticHelp` 和表单帮助接口为 **experimental**。字段名称、值、范围、可用性和错误仍由原字段声明及业务 owner 提供；辅助呈现不保存另一份草稿，也不判断业务合法性。

`cjguiComposableBoundFormField` 同时构造编辑器和可见校验说明，并把同一字段投影的说明写到编辑器的 `semanticHelp`。生成表单也调用该函数。`cjguiComposableFormFieldHelp(descriptor, projection, ...)` 供多行编辑器等其他字段呈现复用；可补 `helpText`、`readOnly`、`enabled` 和 `unavailableReason`。错误代码保留在公共字段投影中，帮助文字同时保留其具名原因。完整字段值不受影响。

普通节点可声明 `node.semanticHelp = "辅助说明"`，默认空。该事实随窗口候选冻结、比较、发布和退役；说明归空会清除旧说明，拒绝候选保留原已接受场景且不泄露新说明，退役包装不再保留说明。macOS 桥接受最多 8192 UTF-8 字节，超限拒绝候选并沿用已接受场景。

macOS 把说明映射为 `AXHelp`。单行／多行编辑器、复选框、滑块及按钮的写操作进入原有 owner 通道。滑块只提供原有步长的增减动作，范围和值从已接受声明读取。只读字段仍可读取、聚焦和选择，其值不可通过 AX 修改；禁用及当前模态作用域之外的控件不可接受写操作。退役包装不会因数字 ID 重用而重新指向新节点。AppKit 的动作和可写属性通过 `isAccessibilitySelectorAllowed:` 按当前节点收窄。

普通整值窗口和显式范围增量窗口沿用各自现有入口。生成表单只有在窗口已启用范围增量运输时才自动建立范围会话；关闭运输时仍执行原来的整值字段 writer。

共同 Python 客户端的 typed 读取会检查响应种类和 `ERROR` 包。合法空投影仍为空；`unauthorized_action` 等拒绝原因抛出 `GeneratedUiError`，端点替换和本地超时沿用已有专用异常。失败的能力刷新不会留下旧缓存供下次读取冒充成功。不自动放宽授权或重发请求。

正常消费者位于 [generated_collection/src/accessibility.cj](examples/generated_collection/src/accessibility.cj)，以 `--accessibility` 启动。它复用规则 owner、FormFeedback 和原有公开客户端，包含手写／生成字段、多行呈现、只读／禁用镜像及滚动。

其他平台保留共同帮助事实和 typed 客户端修复；本轮未接通其他平台的原生辅助服务，也未做平台验收。实际 VoiceOver 朗读与 AX API 检查分开报告；AX 查询成功本身不能证明旁白体验已通过。

## Wave 14B 弹层、菜单与 dialog 的辅助事实（experimental）

Wave 14B 把打开动作菜单的触发器、真正的值选择弹出按钮、菜单容器、菜单项和命名 dialog 拆成五个公开语义角色。角色编号与 `CJGUI_COMPOSABLE_UI_SEMANTIC_*` 常量绑定；`CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE == 12` 是声明、准备和 accepted scene 校验的共同上限。

| role | 常量 | AppKit 角色 | 用途 |
|---:|---|---|---|
| 8 | `CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON` | `AXMenuButton` | 打开动作菜单的触发器 |
| 9 | `CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON` | `AXPopUpButton` | 真正的值选择弹出按钮 |
| 10 | `CJGUI_COMPOSABLE_UI_SEMANTIC_MENU` | `AXMenu` | 已命名菜单容器 |
| 11 | `CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM` | `AXMenuItem` | 菜单项 |
| 12 | `CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG` | `AXGroup` + `AXDialog` subrole | 已命名 dialog 目标 |

- `semanticKey` 是稳定身份；`semanticParentKey` 对菜单根、dialog 根写**打开它的触发器 key**，对菜单项写**所属菜单 key**。永远不写布局坐标或瞬时 node 序号。
- 角色 8/9 必须声明 `semanticExpandable == true`；角色 10/11/12 必须有非空 `semanticKey` 和非空 `semanticParentKey`；角色 12 还必须有非空 `semanticLabel`。违反时声明辅助函数返回稳定拒绝 token（`popup_trigger_not_expandable` / `popup_target_key_missing` / `popup_parent_key_missing` / `popup_dialog_name_missing`），不会静默降级成普通按钮。
- `semanticState` 的 selected/expandable/expanded/disabled/checked 位原样进入 accepted scene。打开时触发器声明 `expanded: true`，关闭时声明 `false`；accepted transition 会拒绝 `popup_trigger_not_expanded`。
- 只有 accepted layer 才写 accepted transition。观察者发布焦点或播报前必须检查 `CjguiComposableUiPopupTransition.isCurrent()`；旧代次、被替换候选和会话 reset 后的 transition 为 `false`，不得据此播报。
- AppKit 从已接受的树发布触发器的 `AXExpandedChanged`，只向当前菜单元素发送 `AXMenuOpened`。关闭菜单时向仍存活的语义父节点发送 `AXLayoutChanged`，父节点已移除时发给宿主。对话框继续通过 `AXLayoutChanged` 报告结构。
- 指针打开该触发器声明的弹层时，通知间隔从同一触发器实际发出焦点通知的时刻起算，默认 1000 ms。`CJGUI_AX_POPUP_SPEECH_INTERVAL_MS` 接受十进制非负整数，最大 3000 ms，`0` 不额外等待，非法值使用默认值。AXPress（如 VO+Space）抑制菜单角色和具名触发器的前置焦点通知，打开时沿用下一次主队列投递。关闭或替换会使旧投递失效。键盘、输入法和可查询焦点随已接受的目标立即生效，`⌘K` 走原有主队列通知路径。
- `CjguiSearchableSelectionPanel` 自带 dialog 语义：根节点为角色 12、`semanticKey == "search-panel-<scope>"`、`semanticParentKey` 为 opener key；`⌘K` 的第一个字符只应用一次，初始焦点是 query（不是程序化选中文本），Esc 用 `restoreTarget` 的 `start:end` 书签恢复原输入框和选区。`closeReason()` 返回 `escape` / `activate` 等稳定 token。
- 这些角色和 transition 事实是机器可查的 AX 契约；物理 VoiceOver 的“触发器先播报、再播报打开的层”仍是单独的现场验收项，不能用 AX 查询成功替代。

实现位置：`src/composable_ui_geometry.cj`（角色常量）、`src/composable_ui_popup_semantics.cj`（声明与 accepted transition）、`src/composable_ui_search_panel.cj`（搜索面板 dialog）、`native/cjgui_macos_accessibility_state.m`（AppKit 角色/expanded 通知）。
